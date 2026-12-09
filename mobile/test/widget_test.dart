import 'package:flutter_test/flutter_test.dart';

import 'package:ootd/main.dart';

void main() {
  testWidgets('App opens on the wardrobe screen', (tester) async {
    await tester.pumpWidget(const OotdApp());
    expect(find.text('My Wardrobe'), findsOneWidget);
    expect(find.text('Add item'), findsOneWidget);
  });
}
