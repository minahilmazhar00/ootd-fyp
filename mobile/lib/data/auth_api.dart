import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// The signed-in account, as the server describes it.
class AccountUser {
  final int id;
  final String name;
  final String email;
  final Map<String, dynamic> preferences;
  final Map<String, dynamic> taste;

  const AccountUser({
    required this.id,
    required this.name,
    required this.email,
    this.preferences = const {},
    this.taste = const {},
  });

  factory AccountUser.fromJson(Map<String, dynamic> j) => AccountUser(
    id: j['id'] as int,
    name: j['name'] as String,
    email: j['email'] as String,
    preferences: (j['preferences'] as Map<String, dynamic>?) ?? {},
    taste: (j['taste'] as Map<String, dynamic>?) ?? {},
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'email': email, 'preferences': preferences, 'taste': taste};

  String get firstName => name.trim().isEmpty ? 'lovely' : name.trim().split(' ').first;
  String get initial => name.trim().isEmpty ? 'O' : name.trim()[0].toUpperCase();
}

/// An error from the server with its HTTP status (0 = couldn't reach the server).
class AuthException implements Exception {
  final String message;
  final int status;
  AuthException(this.message, this.status);

  bool get offline => status == 0;
  @override
  String toString() => message;
}

/// Calls the backend's /auth endpoints.
class AuthApi {
  final String baseUrl;
  final http.Client _client;
  static const _timeout = Duration(seconds: 20);

  AuthApi(this.baseUrl, {http.Client? client}) : _client = client ?? http.Client();

  Future<({String token, AccountUser user})> register(
    String name,
    String email,
    String password,
    String confirm,
  ) async {
    final j = await _send(
      'POST',
      '/auth/register',
      body: {'name': name, 'email': email, 'password': password, 'confirm_password': confirm},
    );
    return (token: j['access_token'] as String, user: AccountUser.fromJson(j['user'] as Map<String, dynamic>));
  }

  Future<({String token, AccountUser user})> login(String email, String password) async {
    final j = await _send('POST', '/auth/login', body: {'email': email, 'password': password});
    return (token: j['access_token'] as String, user: AccountUser.fromJson(j['user'] as Map<String, dynamic>));
  }

  Future<AccountUser> me(String token) async =>
      AccountUser.fromJson(await _send('GET', '/auth/me', token: token) as Map<String, dynamic>);

  Future<AccountUser> updateMe(
    String token, {
    String? name,
    Map<String, dynamic>? preferences,
    Map<String, dynamic>? taste,
  }) async {
    final j = await _send(
      'PATCH',
      '/auth/me',
      token: token,
      body: {'name': ?name, 'preferences': ?preferences, 'taste': ?taste},
    );
    return AccountUser.fromJson(j as Map<String, dynamic>);
  }

  Future<void> logout(String token) => _send('POST', '/auth/logout', token: token);

  Future<String> forgotPassword(String email) async =>
      (await _send('POST', '/auth/forgot-password', body: {'email': email}) as Map<String, dynamic>)['message']
          as String;

  Future<dynamic> _send(String method, String path, {Map<String, dynamic>? body, String? token}) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    http.Response r;
    try {
      r = await http.Response.fromStream(await _client.send(request).timeout(_timeout));
    } on TimeoutException {
      throw AuthException('The server is taking too long. Is the OOTD backend running?', 0);
    } catch (_) {
      throw AuthException("Can't reach the OOTD server at $baseUrl. Check it's running and on the same network.", 0);
    }
    if (r.statusCode >= 400) throw AuthException(errorMessage(r), r.statusCode);
    return r.body.isEmpty ? null : jsonDecode(r.body);
  }
}

/// Turns an error response into one readable sentence (FastAPI 422s carry a list of problems).
String errorMessage(http.Response r) {
  try {
    final detail = (jsonDecode(r.body) as Map<String, dynamic>)['detail'];
    if (detail is String) return detail;
    if (detail is List && detail.isNotEmpty) {
      final first = detail.first as Map<String, dynamic>;
      final field = (first['loc'] as List?)?.last;
      var msg = (first['msg'] as String? ?? 'Invalid input').replaceFirst('Value error, ', '');
      if (field == 'email') msg = "That email doesn't look quite right";
      return msg;
    }
  } catch (_) {}
  return switch (r.statusCode) {
    401 => 'Please sign in again',
    429 => 'Too many attempts. Please wait a little and try again.',
    >= 500 => 'Something went wrong on the server. Please try again.',
    _ => 'Request failed (${r.statusCode})',
  };
}
