import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  Widget countdown(Duration left, {bool isStill = false}) => MediaQuery(
    data: MediaQueryData(disableAnimations: isStill),
    child: Directionality(
      textDirection: .ltr,
      child: Countdown(
        left: left,
        builder: (_, left) => Text('${left.inMilliseconds}'),
      ),
    ),
  );

  testWidgets('runs down to zero and stays there', (tester) async {
    await tester.pumpWidget(countdown(const Duration(seconds: 10)));
    expect(find.text('10000'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('6000'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('0'), findsOneWidget);
    expect(await tester.pumpAndSettle(), 1);
  });

  testWidgets('goes on with news, and not with the same', (tester) async {
    await tester.pumpWidget(countdown(const Duration(seconds: 10)));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(countdown(const Duration(seconds: 10)));
    expect(find.text('6000'), findsOneWidget);
    await tester.pumpWidget(countdown(const Duration(seconds: 5)));
    expect(find.text('5000'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('4000'), findsOneWidget);
  });

  testWidgets('has nothing to do without time', (tester) async {
    await tester.pumpWidget(countdown(Duration.zero));
    expect(find.text('0'), findsOneWidget);
    await tester.pumpWidget(countdown(const Duration(seconds: 5)));
    expect(find.text('5000'), findsOneWidget);
  });

  testWidgets('keeps time for people who want less motion', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      countdown(const Duration(seconds: 10), isStill: true),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('6000'), findsOneWidget);
  });
}
