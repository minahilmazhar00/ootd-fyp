import 'package:image_picker/image_picker.dart';

import 'models.dart';

/// Everything the app needs from "the wardrobe". Two implementations:
///   ApiRepository  - the real FastAPI backend (PostgreSQL + AI tagging + StyleSense)
///   DemoRepository - offline sample wardrobe with simulated AI, for demos without a server
abstract interface class WardrobeRepository {
  bool get isDemo;

  Future<List<Item>> items();

  /// Uploads a photo; the AI fills in category, colour, material and mood tags.
  Future<Item> addItem(XFile photo);

  Future<Item> updateItem(int id, {String? category, String? colour, String? material});

  Future<void> deleteItem(int id);

  /// StyleSense: complete outfits for a mood, optionally built around one piece.
  Future<List<Look>> recommend(String moodKey, {int? anchorId, int limit = 3});

  Future<List<SavedLook>> savedLooks();

  Future<SavedLook> saveLook(Look look, String name);

  Future<void> deleteSavedLook(int id);
}

class RepositoryException implements Exception {
  final String message;
  RepositoryException(this.message);
  @override
  String toString() => message;
}
