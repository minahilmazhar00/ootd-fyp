// Front-end tests: form validation, sign in / sign up / sign out against a fake server,
// and that every wardrobe request carries the login token.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ootd/data/api_repository.dart';
import 'package:ootd/data/auth_api.dart';
import 'package:ootd/data/repository.dart';
import 'package:ootd/features/auth/sign_in_screen.dart';
import 'package:ootd/main.dart';
import 'package:ootd/state/app_state.dart';
import 'package:ootd/state/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the token in memory instead of the OS keystore.
class MemoryVault extends TokenVault {
  String? token;
  MemoryVault([this.token]);
  @override
  Future<String?> read() async => token;
  @override
  Future<void> write(String t) async => token = t;
  @override
  Future<void> clear() async => token = null;
}

const _user = {'id': 1, 'name': 'Minahil Mazhar', 'email': 'minahil@example.com', 'preferences': {}, 'taste': {},
  'created_at': '2026-12-13T10:00:00Z'};

/// Accounts the fake server knows, by token.
final _accounts = <String, Map<String, dynamic>>{};

/// A tiny fake of the backend's /auth API.
http.Response fakeServer(http.Request r) {
  final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
  http.Response json(Object o, [int code = 200]) => http.Response(jsonEncode(o), code, headers: {'content-type': 'application/json'});
  switch (r.url.path) {
    case '/auth/login':
      if (body['email'] != 'minahil@example.com') return json({'detail': 'No account found with this email'}, 404);
      if (body['password'] != 'Wardrobe123') return json({'detail': 'Incorrect password'}, 401);
      return json({'access_token': 'tok-123', 'token_type': 'bearer', 'user': _user});
    case '/auth/register':
      if (body['email'] == 'taken@example.com') return json({'detail': 'An account with this email already exists'}, 409);
      final user = {..._user, 'id': 2, 'name': body['name'], 'email': body['email']};
      _accounts['tok-new'] = user;
      return json({'access_token': 'tok-new', 'token_type': 'bearer', 'user': user}, 201);
    case '/auth/me':
      final token = r.headers['Authorization']?.replaceFirst('Bearer ', '');
      final account = token == 'tok-123' ? _user : _accounts[token];
      if (account == null) return json({'detail': 'Please sign in again'}, 401);
      return json({...account, ...body});
    case '/auth/logout':
      return http.Response('', 204);
    case '/auth/forgot-password':
      return json({'message': 'If an account exists for that email, a reset link is on its way.'});
  }
  return json({'detail': 'Not found'}, 404);
}

Future<(ProviderContainer, MemoryVault)> pumpApp(WidgetTester tester, {String? token, Map<String, Object>? prefs}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'settings': '{"onboarded":true}', ...?prefs});
  final p = await SharedPreferences.getInstance();
  final vault = MemoryVault(token);
  final container = ProviderContainer(retry: (_, _) => null, overrides: [
    prefsProvider.overrideWithValue(p),
    initialTokenProvider.overrideWithValue(token),
    tokenVaultProvider.overrideWithValue(vault),
    authApiProvider.overrideWithValue(AuthApi('http://server', client: MockClient((r) async => fakeServer(r)))),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const OotdApp()));
  await tester.pump(const Duration(milliseconds: 500));
  return (container, vault);
}

/// Lets navigation and sheet animations finish (pumpAndSettle would wait on the loaders forever).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Scrolls a button into view, then taps it.
Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pump();
  await tester.tap(find.text(text).last);
}

Finder field(String label) =>
    find.descendant(of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first, matching: find.byType(TextFormField));

void main() {
  // ---------------- validators (positive, negative, boundary) ----------------
  group('validateEmail', () {
    test('TC-FE-01 accepts normal addresses', () {
      expect(validateEmail('minahil@example.com'), isNull);
      expect(validateEmail('  first.last+ootd@uni.edu.pk '), isNull);
    });
    test('TC-FE-02 rejects empty and malformed', () {
      for (final v in [null, '', '   ', 'minahil', 'minahil@', '@example.com', 'a@b', 'a b@example.com', 'a@@example.com']) {
        expect(validateEmail(v), isNotNull, reason: '$v');
      }
    });
    test('TC-FE-03 length boundary 254', () {
      final local = 'a' * 64;
      final domain = '${'b' * 63}.${'c' * 63}.${'d' * 50}.com'; // 64+1+184 = 249 chars
      expect(validateEmail('$local@$domain'), isNull);
      expect(validateEmail('${'a' * 300}@example.com'), isNotNull);
    });
  });

  group('validateNewPassword', () {
    test('TC-FE-04 rules and boundaries', () {
      expect(validateNewPassword(''), isNotNull);
      expect(validateNewPassword('Abcdef1'), isNotNull); // 7
      expect(validateNewPassword('Abcdefg1'), isNull); // 8
      expect(validateNewPassword('A1${'x' * 126}'), isNull); // 128
      expect(validateNewPassword('A1${'x' * 127}'), isNotNull); // 129
      expect(validateNewPassword('abcdefgh'), isNotNull); // no number
      expect(validateNewPassword('12345678'), isNotNull); // no letter
      expect(validateNewPassword(' Abcdefg1'), isNotNull); // outer space
    });
    test('TC-FE-05 sign-in password only needs to be present', () {
      expect(validatePassword(''), isNotNull);
      expect(validatePassword('x'), isNull);
    });
  });

  group('validateName', () {
    test('TC-FE-06 name rules and 60-character boundary', () {
      expect(validateName(''), isNotNull);
      expect(validateName('   '), isNotNull);
      expect(validateName('Minahil'), isNull);
      expect(validateName('N' * 60), isNull);
      expect(validateName('N' * 61), isNotNull);
      expect(validateName('<b>Mina</b>'), isNotNull);
    });
  });

  test('TC-FE-07 server error messages become one readable sentence', () {
    expect(errorMessage(http.Response('{"detail":"Incorrect password"}', 401)), 'Incorrect password');
    expect(
      errorMessage(http.Response('{"detail":[{"loc":["body","email"],"msg":"value is not a valid email address"}]}', 422)),
      "That email doesn't look quite right",
    );
    expect(errorMessage(http.Response('<html>oops</html>', 500)), contains('Something went wrong'));
  });

  // ---------------- screens against the fake server ----------------
  testWidgets('TC-FE-08 sign in with empty fields shows both errors and stays put', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Please enter your email address'), findsOneWidget);
    expect(find.text('Please enter your password'), findsOneWidget);
    expect(find.text('Good to see you!'), findsOneWidget);
  });

  testWidgets('TC-FE-09 unregistered email and wrong password are explained', (tester) async {
    await pumpApp(tester);
    await tester.enterText(field('Email address'), 'nobody@example.com');
    await tester.enterText(field('Password'), 'Wardrobe123');
    await tester.tap(find.text('Sign in'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('No account found'), findsOneWidget);

    await tester.enterText(field('Email address'), 'minahil@example.com');
    await tester.enterText(field('Password'), 'Wrong1234');
    await tester.tap(find.text('Sign in'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Incorrect password'), findsOneWidget);
    expect(find.text('Good to see you!'), findsOneWidget);
  });

  testWidgets('TC-FE-10 correct details sign in, store the token and open Home; sign out clears it', (tester) async {
    final (container, vault) = await pumpApp(tester);
    await tester.enterText(field('Email address'), 'minahil@example.com');
    await tester.enterText(field('Password'), 'Wardrobe123');
    await tester.tap(find.text('Sign in'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(vault.token, 'tok-123');
    expect(container.read(sessionProvider)?.user.name, 'Minahil Mazhar');
    expect(find.text('Hello, Minahil!'), findsOneWidget);

    await container.read(sessionProvider.notifier).signOut();
    await tester.pump(const Duration(milliseconds: 500));
    expect(vault.token, isNull);
    expect(find.text('Good to see you!'), findsOneWidget);
  });

  testWidgets('TC-FE-11 create account validates, then signs up', (tester) async {
    final (container, vault) = await pumpApp(tester);
    await tapText(tester, 'Create an account');
    await settle(tester);
    await tapText(tester, 'Create account');
    await tester.pump();
    expect(find.text('What should we call you?'), findsOneWidget);
    expect(find.text('Please choose a password'), findsOneWidget);
    expect(find.text('Please confirm your password'), findsOneWidget);

    await tester.enterText(field('Your name'), 'Laiba');
    await tester.enterText(field('Email address'), 'taken@example.com');
    await tester.enterText(field('Password'), 'Wardrobe123');
    await tester.enterText(field('Confirm password'), 'Wardrobe124');
    await tapText(tester, 'Create account');
    await tester.pump();
    expect(find.text("Passwords don't match"), findsOneWidget);

    await tester.enterText(field('Confirm password'), 'Wardrobe123');
    await tapText(tester, 'Create account');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('already exists'), findsOneWidget);

    await tester.enterText(field('Email address'), 'laiba@example.com');
    await tapText(tester, 'Create account');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(vault.token, 'tok-new');
    expect(container.read(sessionProvider)?.user.email, 'laiba@example.com');
  });

  testWidgets('TC-FE-12 forgot password sends the request and confirms', (tester) async {
    await pumpApp(tester);
    await tapText(tester, 'Forgot password?');
    await settle(tester);
    await tapText(tester, 'Send reset link');
    await tester.pump();
    expect(find.text('Please enter your email address'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, 'minahil@example.com');
    await tapText(tester, 'Send reset link');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('reset link is on its way'), findsOneWidget);
  });

  testWidgets('TC-FE-13 a revoked token on start-up sends the user back to sign in', (tester) async {
    await pumpApp(tester, token: 'revoked', prefs: {'account': jsonEncode(_user)});
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Good to see you!'), findsOneWidget);
  });

  testWidgets('TC-FE-14 a valid stored token opens the app directly', (tester) async {
    await pumpApp(tester, token: 'tok-123', prefs: {'account': jsonEncode(_user)});
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Hello, Minahil!'), findsOneWidget);
  });

  // ---------------- API client ----------------
  test('TC-FE-15 every wardrobe request carries the token; a 401 ends the session', () async {
    final seen = <String?>[];
    var expired = false;
    final repo = ApiRepository('http://server', 'tok-123', onUnauthorised: () => expired = true,
        client: MockClient((r) async {
      seen.add(r.headers['Authorization']);
      return r.url.path == '/items'
          ? http.Response('[]', 200)
          : http.Response('{"detail":"Please sign in again"}', 401);
    }));
    expect(await repo.items(), isEmpty);
    await expectLater(repo.savedLooks(), throwsA(isA<RepositoryException>()));
    expect(seen, ['Bearer tok-123', 'Bearer tok-123']);
    expect(expired, isTrue);
  });

  test('TC-FE-16 without a token nothing is sent', () async {
    var calls = 0;
    final repo = ApiRepository('http://server', null, client: MockClient((r) async {
      calls++;
      return http.Response('[]', 200);
    }));
    await expectLater(repo.items(), throwsA(isA<RepositoryException>()));
    expect(calls, 0);
  });
}
