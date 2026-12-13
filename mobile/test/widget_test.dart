import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ootd/main.dart';
import 'package:ootd/state/app_state.dart';
import 'package:ootd/state/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpApp(WidgetTester tester, Map<String, Object> prefs, {String? token}) async {
  tester.view.physicalSize = const Size(1080, 2340); // a typical phone
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    retry: (_, _) => null,
    overrides: [prefsProvider.overrideWithValue(p), initialTokenProvider.overrideWithValue(token)],
    child: const OotdApp(),
  ));
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('first launch shows onboarding', (tester) async {
    await pumpApp(tester, {});
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('signed-in user lands on Home with the nav bar', (tester) async {
    await pumpApp(tester, {
      'settings': '{"onboarded":true}',
      'account': '{"id":1,"name":"Minahil","email":"minahil@example.com","preferences":{},"taste":{}}',
    }, token: 'tok');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Closet'), findsWidgets);
    expect(find.text('Stylist'), findsWidgets);
    expect(find.text('Saved'), findsWidgets);
  });
}
