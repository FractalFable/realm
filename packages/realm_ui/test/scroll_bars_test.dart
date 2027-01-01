import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  const long = SingleChildScrollView(child: SizedBox(height: 5000, width: 200));

  Future<void> pump(
    WidgetTester tester, {
    required RealmFinish finish,
    int color = 0xFFE8261C,
    Widget home = long,
  }) => tester.pumpWidget(
    RealmApp(
      title: 'Example',
      branding: AppBranding(name: 'Example', primaryColorArgb: color),
      brightness: .dark,
      finish: finish,
      home: home,
    ),
  );

  for (final finish in RealmFinish.values) {
    testWidgets('bars have the color of the app in $finish', (tester) async {
      for (final color in [0xFFE8261C, 0xFF1D6FE8]) {
        await pump(tester, finish: finish, color: color);
        final bar = find.byType(RawScrollbar);
        final splash = tester.element(bar).colors.splash;
        expect(tester.widget<RawScrollbar>(bar).thumbColor, splash);

        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -300),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.descendant(of: bar, matching: find.byType(CustomPaint)).first,
          finish == .ink
              ? (paints..path(color: splash))
              : (paints..rrect(color: splash)),
        );
        await tester.pumpAndSettle(const Duration(seconds: 1));
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  testWidgets('a phone has no bars', (tester) async {
    await pump(tester, finish: .ink);
    expect(find.byType(RawScrollbar), findsNothing);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('the slanted edge of a dialog does not cut its bar', (
    tester,
  ) async {
    await pump(
      tester,
      finish: .ink,
      home: const RealmDialogFrame(child: long),
    );
    expect(
      tester.widget<RawScrollbar>(find.byType(RawScrollbar)).crossAxisMargin,
      greaterThan(-InkCut.sheet.bottomRight.dx),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
