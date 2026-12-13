import 'package:image_picker/image_picker.dart';

import 'models.dart';

/// Everything the app needs from "the wardrobe", implemented by ApiRepository:
/// the FastAPI backend (PostgreSQL + AI tagging + StyleSense), as the signed-in user.
abstract interface class WardrobeRepository {
  Future<List<Item>> items();

  /// Uploads a photo; the AI fills in category, colour, material and mood tags.
  Future<Item> addItem(XFile photo);

  /// Rename a piece or correct its tags (only the given fields change).
  Future<Item> updateItem(int id, {String? name, String? category, String? colour, String? material});

  Future<void> deleteItem(int id);

  /// StyleSense: complete outfits for a mood, optionally built around one piece.
  Future<LookResults> recommend(String moodKey, {int? anchorId, int limit = 3});

  /// Like (true) or pass (false) on a suggested look; stored against that suggestion.
  Future<void> lookFeedback(int recommendationId, {required bool liked});

  Future<List<SavedLook>> savedLooks();

  Future<SavedLook> saveLook(Look look, String name);

  Future<void> deleteSavedLook(int id);

  /// "Wore it today": returns the items with their new last-worn date.
  Future<List<Item>> wore(List<int> itemIds);

  Future<void> clearWearLog();

  /// Planned looks between two days (inclusive), keyed yyyy-mm-dd.
  Future<Map<String, SavedLook>> plans(DateTime start, DateTime end);

  Future<void> plan(DateTime day, SavedLook look);

  Future<void> clearPlan(DateTime day);
}

String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class RepositoryException implements Exception {
  final String message;
  RepositoryException(this.message);
  @override
  String toString() => message;
}
