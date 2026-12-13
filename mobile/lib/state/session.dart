import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/auth_api.dart';
import 'app_state.dart';

/// A signed-in session: the login token (kept in the OS keystore) and the account.
class Session {
  final String token;
  final AccountUser user;
  const Session(this.token, this.user);
}

/// Login token storage: Android Keystore / iOS Keychain / encrypted browser storage.
class TokenVault {
  static const _key = 'ootd_access_token';
  final FlutterSecureStorage _storage;
  const TokenVault([this._storage = const FlutterSecureStorage()]);

  Future<String?> read() async {
    try {
      return await _storage.read(key: _key);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String token) => _storage.write(key: _key, value: token);
  Future<void> clear() => _storage.delete(key: _key);
}

final tokenVaultProvider = Provider<TokenVault>((ref) => const TokenVault());

/// The token found at start-up (read in main() before the first frame).
final initialTokenProvider = Provider<String?>((ref) => null);

final authApiProvider = Provider<AuthApi>((ref) => AuthApi(ref.watch(settingsProvider.select((s) => s.serverUrl))));

class SessionNotifier extends Notifier<Session?> {
  static const _userKey = 'account';

  @override
  Session? build() {
    final token = ref.read(initialTokenProvider);
    final cached = ref.read(storeProvider).readJson<Map<String, dynamic>>(_userKey);
    if (token == null || cached == null) return null;
    final session = Session(token, AccountUser.fromJson(cached));
    Future.microtask(_revalidate); // confirm the token is still valid; refresh name / preferences
    return session;
  }

  Future<void> _revalidate() async {
    final s = state;
    if (s == null) return;
    try {
      _apply(Session(s.token, await ref.read(authApiProvider).me(s.token)));
    } on AuthException catch (e) {
      if (e.status == 401) await expire(); // offline: keep the cached session and carry on
    }
  }

  Future<void> signIn(String email, String password) async {
    final r = await ref.read(authApiProvider).login(email.trim(), password);
    await _start(r.token, r.user);
  }

  Future<void> register(String name, String email, String password, String confirm) async {
    final r = await ref.read(authApiProvider).register(name.trim(), email.trim(), password, confirm);
    // A brand-new account starts with whatever was picked on this phone before signing up.
    final prefs = ref.read(settingsProvider).preferencesJson();
    AccountUser user = r.user;
    try {
      user = await ref.read(authApiProvider).updateMe(r.token, preferences: prefs);
    } catch (_) {}
    await _start(r.token, user);
  }

  Future<void> _start(String token, AccountUser user) async {
    await ref.read(tokenVaultProvider).write(token);
    _apply(Session(token, user));
  }

  void _apply(Session session) {
    state = session;
    ref.read(storeProvider).writeJson(_userKey, session.user.toJson());
    ref.read(settingsProvider.notifier).loadPreferences(session.user.preferences);
  }

  /// Saves the account's preferences / learnt taste / name on the server.
  Future<void> saveProfile({String? name, Map<String, dynamic>? preferences, Map<String, dynamic>? taste}) async {
    final s = state;
    if (s == null) return;
    final user = await ref.read(authApiProvider).updateMe(s.token, name: name, preferences: preferences, taste: taste);
    state = Session(s.token, user);
    await ref.read(storeProvider).writeJson(_userKey, user.toJson());
  }

  /// Sign out: the server revokes every token of this account, then the phone forgets it.
  Future<void> signOut() async {
    final s = state;
    if (s != null) {
      try {
        await ref.read(authApiProvider).logout(s.token);
      } catch (_) {} // offline: the token is still removed from this phone
    }
    await expire();
  }

  /// Forget the session locally (e.g. the server said the token is no longer valid).
  Future<void> expire() async {
    await ref.read(tokenVaultProvider).clear();
    await ref.read(storeProvider).writeJson(_userKey, null);
    state = null;
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, Session?>(SessionNotifier.new);
