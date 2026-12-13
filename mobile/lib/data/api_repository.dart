import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'local_store.dart';
import 'models.dart';
import 'repository.dart';

/// Talks to the FastAPI backend (see backend/README for the endpoint list).
class ApiRepository implements WardrobeRepository {
  final String baseUrl;
  final LocalStore store; // item names and saved-look names live on the phone
  static const _timeout = Duration(seconds: 20);
  static const _uploadTimeout = Duration(minutes: 3); // first upload may wait for the AI model

  ApiRepository(this.baseUrl, this.store);

  @override
  bool get isDemo => false;

  Item _item(Map<String, dynamic> j) => Item.fromApi(j, baseUrl, name: store.itemName(j['id'] as int));

  @override
  Future<List<Item>> items() async {
    final list = await _get('/items') as List<dynamic>;
    return list.map((e) => _item(e as Map<String, dynamic>)).toList();
  }

  @override
  Future<Item> addItem(XFile photo) async {
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/items'))
      ..files.add(http.MultipartFile.fromBytes('file', await photo.readAsBytes(), filename: photo.name));
    final response = await _guard(() async => http.Response.fromStream(await request.send().timeout(_uploadTimeout)));
    return _item(_decode(response) as Map<String, dynamic>);
  }

  @override
  Future<Item> updateItem(int id, {String? category, String? colour, String? material}) async {
    final body = {
      'category': ?category,
      'colour': ?colour,
      'material': ?material,
    };
    if (body.isEmpty) return (await items()).firstWhere((i) => i.id == id);
    final response = await _guard(() => http
        .patch(Uri.parse('$baseUrl/items/$id'), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
        .timeout(_timeout));
    return _item(_decode(response) as Map<String, dynamic>);
  }

  @override
  Future<void> deleteItem(int id) async {
    final response = await _guard(() => http.delete(Uri.parse('$baseUrl/items/$id')).timeout(_timeout));
    _decode(response);
    await store.setItemName(id, null);
  }

  @override
  Future<List<Look>> recommend(String moodKey, {int? anchorId, int limit = 3}) async {
    final query = {'mood': moodKey, 'limit': '$limit', if (anchorId != null) 'anchor_id': '$anchorId'};
    final json = await _get('/outfit', query) as Map<String, dynamic>;
    return (json['outfits'] as List<dynamic>).map((o) {
      final m = o as Map<String, dynamic>;
      return Look(
        items: (m['items'] as Map<String, dynamic>).map((slot, v) => MapEntry(slot, _item(v as Map<String, dynamic>))),
        score: (m['score'] as num).toDouble(),
        breakdown: (m['breakdown'] as Map<String, dynamic>).map((k, v) => MapEntry(k, (v as num).toDouble())),
        reason: m['reason'] as String,
        moodKey: moodKey,
      );
    }).toList();
  }

  @override
  Future<List<SavedLook>> savedLooks() async {
    final list = await _get('/saved-outfits') as List<dynamic>;
    return list.map((e) {
      final m = e as Map<String, dynamic>;
      final id = m['id'] as int;
      return SavedLook(
        id: id,
        name: store.lookName(id) ?? 'The ${(m['mood_label'] as String).toLowerCase()} edit',
        moodKey: m['mood'] as String,
        items: (m['items'] as List<dynamic>).map((i) => _item(i as Map<String, dynamic>)).toList(),
        score: (m['score'] as num?)?.toDouble(),
        reason: m['reason'] as String?,
        savedAt: DateTime.tryParse(m['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<SavedLook> saveLook(Look look, String name) async {
    final response = await _guard(() => http
        .post(
          Uri.parse('$baseUrl/saved-outfits'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'mood': look.moodKey,
            'item_ids': look.orderedItems.map((i) => i.id).toList(),
            'score': look.score,
            'reason': look.reason,
          }),
        )
        .timeout(_timeout));
    final m = _decode(response) as Map<String, dynamic>;
    final id = m['id'] as int;
    await store.setLookName(id, name);
    return SavedLook(
      id: id,
      name: name,
      moodKey: look.moodKey,
      items: look.orderedItems,
      score: look.score,
      reason: look.reason,
      savedAt: DateTime.now(),
    );
  }

  @override
  Future<void> deleteSavedLook(int id) async {
    final response = await _guard(() => http.delete(Uri.parse('$baseUrl/saved-outfits/$id')).timeout(_timeout));
    _decode(response);
    await store.setLookName(id, null);
  }

  // ---------------- helpers ----------------
  Future<dynamic> _get(String path, [Map<String, String>? query]) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final response = await _guard(() => http.get(uri).timeout(_timeout));
    return _decode(response);
  }

  Future<http.Response> _guard(Future<http.Response> Function() call) async {
    try {
      return await call();
    } on TimeoutException {
      throw RepositoryException('The server is taking too long. Is the backend running?');
    } on SocketException {
      throw RepositoryException("Can't reach the OOTD server at $baseUrl. Check it's running and on the same network.");
    } on http.ClientException {
      throw RepositoryException("Can't reach the OOTD server at $baseUrl.");
    }
  }

  dynamic _decode(http.Response r) {
    if (r.statusCode >= 400) {
      var message = 'Server error ${r.statusCode}';
      try {
        message = (jsonDecode(r.body) as Map<String, dynamic>)['detail'].toString();
      } catch (_) {}
      throw RepositoryException(message);
    }
    return r.body.isEmpty ? null : jsonDecode(r.body);
  }
}
