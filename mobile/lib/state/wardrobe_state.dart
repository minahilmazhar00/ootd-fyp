import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../data/models.dart';
import '../data/repository.dart';
import '../data/taxonomy.dart';
import 'app_state.dart';
import 'session.dart';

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

  /// Saves only what changed: a new name and/or corrected tags.
  Future<Item> edit(Item item, {String? name, String? category, String? colour, String? material}) async {
    final changedName = name != null && name != item.name ? name : null;
    final changedCategory = category != item.category ? category : null;
    final changedColour = colour != item.colour ? colour : null;
    final changedMaterial = material != item.material ? material : null;
    if ([changedName, changedCategory, changedColour, changedMaterial].every((v) => v == null)) return item;
    final updated = await ref.read(repositoryProvider).updateItem(
          item.id,
          name: changedName,
          category: changedCategory,
          colour: changedColour,
          material: changedMaterial,
        );
    _replace(updated);
    return updated;
  }

  /// Puts fresher copies of items (e.g. after logging a wear) into the closet.
  void applyItems(List<Item> fresh) {
    final byId = {for (final i in fresh) i.id: i};
    state = AsyncData([for (final i in state.value ?? <Item>[]) byId[i.id] ?? i]);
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

/// When each item was last worn (stored as wear events on the server; drives "Rediscover").
class WearLogNotifier extends Notifier<Map<int, DateTime>> {
  static const underwornDays = 21;

  @override
  Map<int, DateTime> build() {
    final items = ref.watch(closetProvider).value ?? [];
    return {for (final i in items) if (i.lastWorn != null) i.id: i.lastWorn!};
  }

  Future<void> wore(Iterable<Item> items) async {
    final updated = await ref.read(repositoryProvider).wore(items.map((i) => i.id).toSet().toList());
    ref.read(closetProvider.notifier).applyItems(updated);
  }

  Future<void> clear() async {
    await ref.read(repositoryProvider).clearWearLog();
    await ref.read(closetProvider.notifier).refresh();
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

/// The learnt taste lives on the account (users.taste), so it follows the user between devices.
class TasteNotifier extends Notifier<TasteProfile> {
  @override
  TasteProfile build() {
    final j = ref.watch(sessionProvider.select((s) => s?.user.taste));
    return j == null || j.isEmpty ? const TasteProfile() : TasteProfile.fromJson(j);
  }

  Future<void> _persist() => ref.read(sessionProvider.notifier).saveProfile(taste: state.toJson());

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
    try {
      await _persist();
    } catch (_) {
      // Learning still applies for this session; it is saved with the next successful change.
    }
  }

  Future<void> reset() async {
    state = const TasteProfile();
    await _persist();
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

/// Outfit planner for the current Monday-Sunday week, keyed by yyyy-mm-dd (stored on the server).
class PlannerNotifier extends AsyncNotifier<Map<String, SavedLook>> {
  static String keyOf(DateTime d) => dayKey(d);

  static (DateTime, DateTime) thisWeek() {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
    return (monday, monday.add(const Duration(days: 6)));
  }

  @override
  Future<Map<String, SavedLook>> build() {
    ref.watch(savedLooksProvider.select((v) => v.value?.length)); // a deleted look also leaves the plan
    final (start, end) = thisWeek();
    return ref.watch(repositoryProvider).plans(start, end);
  }

  Future<void> plan(DateTime day, SavedLook look) async {
    await ref.read(repositoryProvider).plan(day, look);
    state = AsyncData({...?state.value, keyOf(day): look});
  }

  Future<void> clear(DateTime day) async {
    await ref.read(repositoryProvider).clearPlan(day);
    state = AsyncData({...?state.value}..remove(keyOf(day)));
  }
}

final plannerProvider = AsyncNotifierProvider<PlannerNotifier, Map<String, SavedLook>>(PlannerNotifier.new);

/// Helpers for item grouping in pickers.
List<Item> itemsInSlot(List<Item> items, String slot) => items.where((i) => i.slot == slot).toList();
String groupLabelOf(String category) => slotLabel(slotOf(category) ?? 'top');
