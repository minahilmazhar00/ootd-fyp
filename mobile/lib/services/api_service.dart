import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../config.dart';
import '../models/item.dart';

/// All calls from the app to the FastAPI backend.
class ApiService {
  static const _timeout = Duration(seconds: 30);
  // The first upload can take a while: the AI model may still be loading.
  static const _uploadTimeout = Duration(minutes: 3);

  Future<List<Item>> getItems({String? category}) async {
    final uri = Uri.parse('$apiBaseUrl/items').replace(
      queryParameters: category == null ? null : {'category': category},
    );
    final list = await _getJson(uri) as List<dynamic>;
    return list.map((e) => Item.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Item> uploadItem(XFile photo) async {
    final request = http.MultipartRequest('POST', Uri.parse('$apiBaseUrl/items'))
      ..files.add(http.MultipartFile.fromBytes(
        'file',
        await photo.readAsBytes(),
        filename: photo.name,
      ));
    final response = await http.Response.fromStream(
      await request.send().timeout(_uploadTimeout),
    );
    _check(response);
    return Item.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<Item> updateItem(int id, {String? category, String? colour}) async {
    final body = <String, dynamic>{};
    if (category != null) body['category'] = category;
    if (colour != null) body['colour'] = colour;
    final response = await http
        .patch(Uri.parse('$apiBaseUrl/items/$id'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body))
        .timeout(_timeout);
    _check(response);
    return Item.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<void> deleteItem(int id) async {
    final response =
        await http.delete(Uri.parse('$apiBaseUrl/items/$id')).timeout(_timeout);
    _check(response);
  }

  Future<List<String>> getCategories() async {
    final list = await _getJson(Uri.parse('$apiBaseUrl/categories')) as List<dynamic>;
    return list.map((e) => (e as Map<String, dynamic>)['name'] as String).toList();
  }

  Future<List<String>> getColours() async {
    final list = await _getJson(Uri.parse('$apiBaseUrl/colours')) as List<dynamic>;
    return list.map((e) => (e as Map<String, dynamic>)['name'] as String).toList();
  }

  Future<List<Mood>> getMoods() async {
    final list = await _getJson(Uri.parse('$apiBaseUrl/moods')) as List<dynamic>;
    return list.map((e) {
      final m = e as Map<String, dynamic>;
      return Mood(m['key'] as String, m['label'] as String);
    }).toList();
  }

  Future<OutfitResult> getOutfits(String mood, {int? anchorId}) async {
    final uri = Uri.parse('$apiBaseUrl/outfit').replace(queryParameters: {
      'mood': mood,
      if (anchorId != null) 'anchor_id': '$anchorId',
    });
    final json = await _getJson(uri) as Map<String, dynamic>;
    return OutfitResult(
      json['mood_label'] as String,
      (json['outfits'] as List<dynamic>)
          .map((e) => Outfit.fromJson(e as Map<String, dynamic>))
          .toList(),
      json['message'] as String?,
    );
  }

  Future<dynamic> _getJson(Uri uri) async {
    final response = await http.get(uri).timeout(_timeout);
    _check(response);
    return jsonDecode(response.body);
  }

  void _check(http.Response response) {
    if (response.statusCode >= 400) {
      String message = 'Server error ${response.statusCode}';
      try {
        message = (jsonDecode(response.body) as Map<String, dynamic>)['detail']
            .toString();
      } catch (_) {}
      throw Exception(message);
    }
  }
}
