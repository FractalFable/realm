import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));

  Widget button(String name) =>
      RealmButton(key: ValueKey(name), onPressed: () {}, child: Text(name));

  Future<void> pump(
    WidgetTester tester, {
    required double height,
    double headerHeight = 100,
    bool hasBars = true,
    bool fillsHeight = true,
    int rows = 20,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(400, height);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF1565C0,
        ),
        home: Align(
          alignment: .topCenter,
          child: RealmBarsAndBody(
            key: const ValueKey('all'),
            fillsHeight: fillsHeight,
            header: hasBars
                ? SizedBox(height: headerHeight, child: button('top'))
                : null,
            body: SingleChildScrollView(
              key: const ValueKey('body'),
              child: Column(
                children: [for (var i = 0; i < rows; i++) button('row $i')],
              ),
            ),
            footer: hasBars ? button('send') : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('keeps the bars in sight while the body scrolls', (tester) async {
    await pump(tester, height: 600);
    expect(tester.getRect(key('send')).bottom, 600);
    expect(tester.getRect(key('body')).top, 100);
    await tester.drag(key('body'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getRect(key('send')).bottom, 600);
    expect(tester.getRect(key('all')).top, 0);
    expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
  });

  testWidgets('scrolls as a whole where the bars leave no room', (
    tester,
  ) async {
    await pump(tester, height: 300, headerHeight: 280);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(key('body')).height, 150);
    expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
  });

  testWidgets('is only as high as it needs to be, if it may', (tester) async {
    await pump(tester, height: 600, rows: 1, fillsHeight: false);
    expect(tester.getSize(key('all')).height, lessThan(300));
    await pump(tester, height: 600, rows: 1);
    expect(tester.getSize(key('all')).height, 600);
  });

  testWidgets('needs no bars', (tester) async {
    await pump(tester, height: 600, hasBars: false);
    expect(tester.getSize(key('body')).height, 600);
  });

  testWidgets('is as high as it needs to be in a page that scrolls', (
    tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: .ltr,
        child: SingleChildScrollView(
          child: RealmBarsAndBody(
            header: SizedBox(height: 20),
            body: SizedBox(height: 10),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(RealmBarsAndBody)).height, 30);
  });
}
