import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'local_store.dart';
import 'models.dart';
import 'repository.dart';
import 'stylesense_lite.dart';
import 'taxonomy.dart';

/// Offline wardrobe with sample pieces from the design and simulated AI responses.
/// Everything is stored on the phone, so it survives restarts.
class DemoRepository implements WardrobeRepository {
  final LocalStore store;
  DemoRepository(this.store);

  static const _itemsKey = 'demo_items';
  static const _looksKey = 'demo_looks';
  static const _latency = Duration(milliseconds: 450);

  @override
  bool get isDemo => true;

  static List<Item> seed() {
    final now = DateTime.now();
    Item make(int id, String name, String asset, String cat, String colour, String material, int daysAgo) {
      final item = Item(
        id: id,
        name: name,
        image: AssetImageRef('assets/images/demo/$asset.jpg'),
        category: cat,
        confidence: 0.96,
        colour: colour,
        tone: toneOf(colour),
        material: material,
        createdAt: now.subtract(Duration(days: daysAgo)),
      );
      return item.copyWith(moodTags: suitedMoods(item));
    }

    return [
      make(1, 'Straight jeans', 'jeans', 'jeans', 'blue', 'denim', 3),
      make(2, 'Lilac tee', 'lilac_tee', 't-shirt', 'lavender', 'cotton', 40),
      make(3, 'Mint midi', 'mint_dress', 'dress', 'mint', 'linen', 30),
      make(4, 'Everyday sneakers', 'cream_sneakers', 'sneakers', 'off-white', 'canvas', 12),
    ];
  }

  List<Item> _load() {
    final raw = store.readJson<List<dynamic>>(_itemsKey);
    if (raw == null) return seed();
    return raw.map((e) => Item.fromLocalJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> _save(List<Item> items) => store.writeJson(_itemsKey, items.map((i) => i.toJson()).toList());

  @override
  Future<List<Item>> items() async {
    await Future<void>.delayed(_latency);
    return _load()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<Item> addItem(XFile photo) async {
    // Keep a private copy of the photo, then "tag" it (simulated: the real tagging runs on the server).
    final dir = await getApplicationDocumentsDirectory();
    final copy = await File(photo.path).copy('${dir.path}/demo_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    final items = _load();
    final id = items.fold<int>(0, (m, i) => i.id > m ? i.id : m) + 1;
    final item = Item(
      id: id,
      image: FileImageRef(copy.path),
      createdAt: DateTime.now(),
      category: 'shirt',
      confidence: 0.64,
      colour: 'white',
      tone: 'neutral',
      material: 'cotton',
      alternatives: const [CategoryGuess('shirt', 0.64), CategoryGuess('blouse', 0.21), CategoryGuess('t-shirt', 0.09)],
    );
    final tagged = item.copyWith(moodTags: suitedMoods(item));
    await _save([...items, tagged]);
    return tagged;
  }

  @override
  Future<Item> updateItem(int id, {String? category, String? colour, String? material}) async {
    final items = _load();
    final idx = items.indexWhere((i) => i.id == id);
    if (idx < 0) throw RepositoryException('Item not found');
    var item = items[idx].copyWith(
      category: category,
      confidence: category != null ? 1.0 : null,
      colour: colour,
      tone: colour != null ? toneOf(colour) : null,
      material: material,
    );
    item = item.copyWith(moodTags: suitedMoods(item));
    items[idx] = item;
    await _save(items);
    return item;
  }

  @override
  Future<void> deleteItem(int id) async {
    await _save(_load()..removeWhere((i) => i.id == id));
  }

  @override
  Future<List<Look>> recommend(String moodKey, {int? anchorId, int limit = 3}) async {
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    return recommendLocally(_load(), moodKey, anchorId: anchorId, limit: limit);
  }

  @override
  Future<List<SavedLook>> savedLooks() async {
    final raw = store.readJson<List<dynamic>>(_looksKey) ?? [];
    final looks = raw.map((e) => SavedLook.fromLocalJson(e as Map<String, dynamic>)).toList();
    return looks..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  }

  @override
  Future<SavedLook> saveLook(Look look, String name) async {
    final looks = await savedLooks();
    final id = looks.fold<int>(0, (m, l) => l.id > m ? l.id : m) + 1;
    final saved = SavedLook(
      id: id,
      name: name,
      moodKey: look.moodKey,
      items: look.orderedItems,
      score: look.score,
      reason: look.reason,
      savedAt: DateTime.now(),
    );
    await store.writeJson(_looksKey, [...looks, saved].map((l) => l.toJson()).toList());
    return saved;
  }

  @override
  Future<void> deleteSavedLook(int id) async {
    final looks = await savedLooks();
    await store.writeJson(_looksKey, looks.where((l) => l.id != id).map((l) => l.toJson()).toList());
  }
}
