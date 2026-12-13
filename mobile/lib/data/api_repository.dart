import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'auth_api.dart';
import 'models.dart';
import 'repository.dart';

/// Talks to the FastAPI backend as the signed-in user (every request carries the login token).
class ApiRepository implements WardrobeRepository {
  final String baseUrl;
  final String? token;
  final void Function()? onUnauthorised; // the session expired or was revoked
  final http.Client _client;
  static const _timeout = Duration(seconds: 20);
  static const _uploadTimeout = Duration(minutes: 3); // first upload may wait for the AI model

  ApiRepository(this.baseUrl, this.token, {this.onUnauthorised, http.Client? client})
    : _client = client ?? http.Client();

  Item _item(dynamic j) => Item.fromApi(j as Map<String, dynamic>, baseUrl);

  SavedLook _look(dynamic e) {
    final m = e as Map<String, dynamic>;
    return SavedLook(
      id: m['id'] as int,
      name: (m['name'] as String?) ?? 'The ${(m['mood_label'] as String).toLowerCase()} edit',
      moodKey: m['mood'] as String,
      items: (m['items'] as List<dynamic>).map(_item).toList(),
      score: (m['score'] as num?)?.toDouble(),
      reason: m['reason'] as String?,
      savedAt: DateTime.tryParse(m['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
    );
  }

  @override
  Future<List<Item>> items() async => (await _send('GET', '/items') as List<dynamic>).map(_item).toList();

  @override
  Future<Item> addItem(XFile photo) async {
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/items'))
      ..files.add(http.MultipartFile.fromBytes('file', await photo.readAsBytes(), filename: photo.name));
    return _item(await _run(request, _uploadTimeout));
  }

  @override
  Future<Item> updateItem(int id, {String? name, String? category, String? colour, String? material}) async {
    final body = {'name': ?name, 'category': ?category, 'colour': ?colour, 'material': ?material};
    return _item(await _send('PATCH', '/items/$id', body: body));
  }

  @override
  Future<void> deleteItem(int id) => _send('DELETE', '/items/$id');

  @override
  Future<LookResults> recommend(String moodKey, {int? anchorId, int limit = 3}) async {
    final query = {'mood': moodKey, 'limit': '$limit', if (anchorId != null) 'anchor_id': '$anchorId'};
    final json = await _send('GET', '/outfit', query: query) as Map<String, dynamic>;
    final looks = (json['outfits'] as List<dynamic>).map((o) {
      final m = o as Map<String, dynamic>;
      return Look(
        items: (m['items'] as Map<String, dynamic>).map((slot, v) => MapEntry(slot, _item(v))),
        score: (m['score'] as num).toDouble(),
        breakdown: (m['breakdown'] as Map<String, dynamic>).map((k, v) => MapEntry(k, (v as num).toDouble())),
        reason: m['reason'] as String,
        moodKey: moodKey,
        recommendationId: m['recommendation_id'] as int?,
      );
    }).toList();
    return LookResults(looks, message: json['message'] as String?);
  }

  @override
  Future<List<SavedLook>> savedLooks() async =>
      (await _send('GET', '/saved-outfits') as List<dynamic>).map(_look).toList();

  @override
  Future<SavedLook> saveLook(Look look, String name) async => _look(
    await _send(
      'POST',
      '/saved-outfits',
      body: {
        'name': name,
        'mood': look.moodKey,
        'item_ids': look.orderedItems.map((i) => i.id).toList(),
        'score': look.score.clamp(0, 1),
        'reason': look.reason,
      },
    ),
  );

  @override
  Future<void> deleteSavedLook(int id) => _send('DELETE', '/saved-outfits/$id');

  @override
  Future<void> lookFeedback(int recommendationId, {required bool liked}) =>
      _send('POST', '/recommendations/$recommendationId/feedback', body: {'liked': liked});

  @override
  Future<List<Item>> wore(List<int> itemIds) async =>
      (await _send('POST', '/items/wear', body: {'item_ids': itemIds, 'day': dayKey(DateTime.now())}) as List<dynamic>)
          .map(_item)
          .toList();

  @override
  Future<void> clearWearLog() => _send('DELETE', '/wear-log');

  @override
  Future<Map<String, SavedLook>> plans(DateTime start, DateTime end) async {
    final list = await _send('GET', '/planner', query: {'start': dayKey(start), 'end': dayKey(end)}) as List<dynamic>;
    return {for (final p in list.cast<Map<String, dynamic>>()) p['day'] as String: _look(p['outfit'])};
  }

  @override
  Future<void> plan(DateTime day, SavedLook look) =>
      _send('PUT', '/planner/${dayKey(day)}', body: {'saved_outfit_id': look.id});

  @override
  Future<void> clearPlan(DateTime day) => _send('DELETE', '/planner/${dayKey(day)}');

  // ---------------- helpers ----------------
  Future<dynamic> _send(String method, String path, {Map<String, String>? query, Object? body}) {
    final request = http.Request(method, Uri.parse('$baseUrl$path').replace(queryParameters: query));
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    return _run(request, _timeout);
  }

  Future<dynamic> _run(http.BaseRequest request, Duration timeout) async {
    if (token == null) {
      onUnauthorised?.call();
      throw RepositoryException('Please sign in again');
    }
    request.headers['Authorization'] = 'Bearer $token';
    http.Response r;
    try {
      r = await http.Response.fromStream(await _client.send(request).timeout(timeout));
    } on TimeoutException {
      throw RepositoryException('The server is taking too long. Is the backend running?');
    } catch (_) {
      throw RepositoryException("Can't reach the OOTD server at $baseUrl. Check it's running and on the same network.");
    }
    if (r.statusCode == 401) {
      onUnauthorised?.call();
      throw RepositoryException('Your session has ended. Please sign in again.');
    }
    if (r.statusCode >= 400) throw RepositoryException(errorMessage(r));
    return r.body.isEmpty ? null : jsonDecode(r.body);
  }
}
