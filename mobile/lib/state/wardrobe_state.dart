import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../data/models.dart';
import '../data/taxonomy.dart';
import 'app_state.dart';

/// The Digital Vault: every item in the closet.
class ClosetNotifier extends AsyncNotifier<List<Item>> {
  @override
  Future<List<Item>> build() => ref.watch(repositoryProvider).items();

  Future<void> refresh() async {
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {
      // the error is shown by the screen watching this provider
    }
  }

  Future<Item> add(XFile photo) async {
    final item = await ref.read(repositoryProvider).addItem(photo);
    state = AsyncData([item, ...?state.value]);
    return item;
  }

  Future<Item> edit(Item item, {String? name, String? category, String? colour, String? material}) async {
    final repo = ref.read(repositoryProvider);
    var updated = item;
    if (category != item.category || colour != item.colour || material != item.material) {
      updated = await repo.updateItem(
        item.id,
        category: category != item.category ? category : null,
        colour: colour != item.colour ? colour : null,
        material: material != item.material ? material : null,
      );
    }
    if (name != null) {
      await ref.read(storeProvider).setItemName(item.id, name);
      updated = updated.copyWith(name: name);
      if (repo.isDemo) await _persistDemoName(updated);
    }
    _replace(updated);
    return updated;
  }

  Future<void> _persistDemoName(Item item) async {
    final store = ref.read(storeProvider);
    final raw = store.readJson<List<dynamic>>('demo_items');
    final items = raw == null
        ? state.value ?? []
        : raw.map((e) => Item.fromLocalJson(e as Map<String, dynamic>)).toList();
    await store.writeJson('demo_items', [for (final i in items) i.id == item.id ? item : i].map((i) => i.toJson()).toList());
  }

  Future<void> remove(Item item) async {
    await ref.read(repositoryProvider).deleteItem(item.id);
    state = AsyncData([...?state.value?.where((i) => i.id != item.id)]);
  }

  void _replace(Item item) =>
      state = AsyncData([for (final i in state.value ?? <Item>[]) i.id == item.id ? item : i]);
}

final closetProvider = AsyncNotifierProvider<ClosetNotifier, List<Item>>(ClosetNotifier.new);

/// Saved looks (lookbook / outfit history).
class SavedLooksNotifier extends AsyncNotifier<List<SavedLook>> {
  @override
  Future<List<SavedLook>> build() => ref.watch(repositoryProvider).savedLooks();

  Future<SavedLook> save(Look look, String name) async {
    final saved = await ref.read(repositoryProvider).saveLook(look, name);
    state = AsyncData([saved, ...?state.value]);
    return saved;
  }

  Future<void> remove(SavedLook look) async {
    await ref.read(repositoryProvider).deleteSavedLook(look.id);
    state = AsyncData([...?state.value?.where((l) => l.id != look.id)]);
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(() => ref.read(repositoryProvider).savedLooks());
  }
}

final savedLooksProvider = AsyncNotifierProvider<SavedLooksNotifier, List<SavedLook>>(SavedLooksNotifier.new);

/// When each item was last worn (for "Rediscover": pieces not worn in 21 days).
class WearLogNotifier extends Notifier<Map<int, DateTime>> {
  static const _key = 'wear_log';
  static const underwornDays = 21;

  @override
  Map<int, DateTime> build() {
    final raw = ref.read(storeProvider).readJson<Map<String, dynamic>>(_key) ?? {};
    return raw.map((k, v) => MapEntry(int.parse(k), DateTime.parse(v as String)));
  }

  Future<void> wore(Iterable<Item> items, [DateTime? when]) async {
    final date = when ?? DateTime.now();
    state = {...state, for (final i in items) i.id: date};
    await ref.read(storeProvider).writeJson(_key, state.map((k, v) => MapEntry('$k', v.toIso8601String())));
  }

  /// Days since an item was last worn (or added, if never worn).
  int idleDays(Item item) => DateTime.now().difference(state[item.id] ?? item.createdAt).inDays;
}

final wearLogProvider = NotifierProvider<WearLogNotifier, Map<int, DateTime>>(WearLogNotifier.new);

final underwornProvider = Provider<AsyncValue<List<Item>>>((ref) {
  ref.watch(wearLogProvider);
  final log = ref.read(wearLogProvider.notifier);
  return ref.watch(closetProvider).whenData((items) {
    final idle = items.where((i) => log.idleDays(i) >= WearLogNotifier.underwornDays).toList()
      ..sort((a, b) => log.idleDays(b).compareTo(log.idleDays(a)));
    return idle;
  });
});

/// Pattern learning (on-device prototype of the proposal's feedback loop): every like / pass /
/// swap / save nudges the user's affinity for colours, categories and moods. Suggestions are then
/// re-ranked with these affinities, so the stylist slowly adapts to the user's own taste.
class TasteProfile {
  final Map<String, double> colours;
  final Map<String, double> categories;
  final Map<String, double> moods;
  final int interactions;

  const TasteProfile({this.colours = const {}, this.categories = const {}, this.moods = const {}, this.interactions = 0});

  Map<String, dynamic> toJson() =>
      {'colours': colours, 'categories': categories, 'moods': moods, 'interactions': interactions};

  factory TasteProfile.fromJson(Map<String, dynamic> j) {
    Map<String, double> m(String k) =>
        ((j[k] as Map<String, dynamic>?) ?? {}).map((k, v) => MapEntry(k, (v as num).toDouble()));
    return TasteProfile(
      colours: m('colours'),
      categories: m('categories'),
      moods: m('moods'),
      interactions: j['interactions'] as int? ?? 0,
    );
  }

  /// -1..1 affinity of this look for the user.
  double affinity(Look look) {
    double avg(Map<String, double> table, Iterable<String?> keys) {
      final values = keys.whereType<String>().map((k) => table[k] ?? 0).toList();
      return values.isEmpty ? 0 : values.reduce((a, b) => a + b) / values.length;
    }

    final items = look.orderedItems;
    return (0.4 * avg(colours, items.map((i) => i.colour)) +
            0.3 * avg(categories, items.map((i) => i.category)) +
            0.3 * (moods[look.moodKey] ?? 0))
        .clamp(-1, 1);
  }

  List<MapEntry<String, double>> top(Map<String, double> table, [int n = 3]) =>
      (table.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value))).take(n).toList();
}

class TasteNotifier extends Notifier<TasteProfile> {
  static const _key = 'taste_profile';

  @override
  TasteProfile build() {
    final j = ref.read(storeProvider).readJson<Map<String, dynamic>>(_key);
    return j == null ? const TasteProfile() : TasteProfile.fromJson(j);
  }

  Future<void> feedback(Look look, double weight) async {
    if (!ref.read(settingsProvider).learnFromFeedback) return;
    Map<String, double> bump(Map<String, double> table, Iterable<String?> keys, double w) {
      final next = {...table};
      for (final k in keys.whereType<String>()) {
        next[k] = ((next[k] ?? 0) * 0.9 + w).clamp(-1.0, 1.0);
      }
      return next;
    }

    final items = look.orderedItems;
    state = TasteProfile(
      colours: bump(state.colours, items.map((i) => i.colour), 0.25 * weight),
      categories: bump(state.categories, items.map((i) => i.category), 0.2 * weight),
      moods: bump(state.moods, [look.moodKey], 0.3 * weight),
      interactions: state.interactions + 1,
    );
    await ref.read(storeProvider).writeJson(_key, state.toJson());
  }

  Future<void> reset() async {
    state = const TasteProfile();
    await ref.read(storeProvider).writeJson(_key, null);
  }

  /// Re-rank StyleSense results with the learnt taste + explicit colour preferences.
  List<Look> personalise(List<Look> looks) {
    final settings = ref.read(settingsProvider);
    if (!settings.learnFromFeedback && settings.lovedColours.isEmpty && settings.avoidColours.isEmpty) return looks;
    final ranked = looks.map((look) {
      var bonus = settings.learnFromFeedback ? 0.12 * state.affinity(look) : 0.0;
      for (final i in look.orderedItems) {
        if (settings.lovedColours.contains(i.colour)) bonus += 0.03;
        if (settings.avoidColours.contains(i.colour)) bonus -= 0.06;
      }
      return look.copyWith(score: (look.score + bonus).clamp(0.0, 1.0), personalised: bonus.abs() > 0.005);
    }).toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return ranked;
  }
}

final tasteProvider = NotifierProvider<TasteNotifier, TasteProfile>(TasteNotifier.new);

/// Outfit planner: one look per day, keyed by yyyy-mm-dd.
class PlannerNotifier extends Notifier<Map<String, SavedLook>> {
  static const _key = 'planner';

  static String keyOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Map<String, SavedLook> build() {
    final raw = ref.read(storeProvider).readJson<Map<String, dynamic>>(_key) ?? {};
    return raw.map((k, v) => MapEntry(k, SavedLook.fromLocalJson(v as Map<String, dynamic>)));
  }

  Future<void> plan(DateTime day, SavedLook look) async {
    state = {...state, keyOf(day): look};
    await _persist();
  }

  Future<void> clear(DateTime day) async {
    state = {...state}..remove(keyOf(day));
    await _persist();
  }

  Future<void> _persist() =>
      ref.read(storeProvider).writeJson(_key, state.map((k, v) => MapEntry(k, v.toJson())));
}

final plannerProvider = NotifierProvider<PlannerNotifier, Map<String, SavedLook>>(PlannerNotifier.new);

/// Helpers for item grouping in pickers.
List<Item> itemsInSlot(List<Item> items, String slot) => items.where((i) => i.slot == slot).toList();
String groupLabelOf(String category) => slotLabel(slotOf(category) ?? 'top');
