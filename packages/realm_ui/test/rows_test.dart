import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

Future<void> pump(WidgetTester tester, Widget child) async {
  tester.view
    ..physicalSize = const Size(400, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RealmApp(
      title: 'Example Venue',
      home: RealmPage(child: Center(child: child)),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a row that is turned off does nothing', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    Widget row({required bool isEnabled}) => RealmTile(
      title: const Text('Table 1'),
      isEnabled: isEnabled,
      onPressed: () => taps++,
    );
    await pump(tester, row(isEnabled: false));
    await tester.tap(find.text('Table 1'), warnIfMissed: false);
    expect(taps, 0);
    expect(
      tester.getSemantics(find.text('Table 1')),
      isSemantics(label: 'Table 1', isButton: true, isEnabled: false),
    );

    await pump(tester, row(isEnabled: true));
    await tester.tap(find.text('Table 1'));
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('a button at the end does not open the row', (tester) async {
    var taps = 0;
    await pump(
      tester,
      RealmExpansion(
        title: const Text('Opening'),
        trailing: RealmIconButton(
          icon: const Icon(RealmIcons.close),
          tooltip: 'Delete',
          onPressed: () => taps++,
        ),
        children: const [Text('Lights')],
      ),
    );
    await tester.tap(find.byType(RealmIconButton));
    await tester.pumpAndSettle();
    expect((taps, find.text('Lights').evaluate().length), (1, 0));

    await tester.tap(find.text('Opening'));
    await tester.pumpAndSettle();
    expect((taps, find.text('Lights').evaluate().length), (1, 1));
  });

  testWidgets('a row can be open at first', (tester) async {
    await pump(
      tester,
      const RealmExpansion(
        title: Text('Opening'),
        isOpen: true,
        children: [Text('Lights')],
      ),
    );
    expect(find.text('Lights'), findsOneWidget);
    await tester.tap(find.text('Opening'));
    await tester.pumpAndSettle();
    expect(find.text('Lights'), findsNothing);
  });

  testWidgets('a radio without a row has a name and room for a finger', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var chosen = 1;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => RadioGroup<int>(
          groupValue: chosen,
          onChanged: (value) => setState(() => chosen = value!),
          child: const Row(
            children: [
              RealmRadio(label: 'First', value: 1),
              RealmRadio(label: 'Second', value: 2),
            ],
          ),
        ),
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(find.bySemanticsLabel('Second'));
    await tester.pump();
    expect(chosen, 2);
    semantics.dispose();
  });

  testWidgets('a bar works in a dialog, also when nobody knows how much', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Widget dialog(double? value) => RealmDialog(
      title: const Text('Wait'),
      content: RealmProgressBar(value: value, semanticsLabel: 'Upload'),
      actions: const [],
    );
    await pump(tester, dialog(0.5));
    expect(
      tester.getSemantics(find.byType(RealmProgressBar)),
      isSemantics(label: 'Upload', value: '50%'),
    );
    await pump(tester, dialog(null));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.getSemantics(find.byType(RealmProgressBar)),
      isSemantics(label: 'Upload', value: ''),
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('an empty field to choose from shows its hint', (tester) async {
    await pump(
      tester,
      RealmSelect<int>(
        value: null,
        label: 'Table',
        hint: 'Choose a table',
        options: const [RealmOption(value: 1, child: Text('Table 1'))],
        onChanged: (_) {},
      ),
    );
    expect(find.text('Choose a table'), findsOneWidget);
  });

  testWidgets('the keyboard does not get into a closed row', (tester) async {
    await pump(
      tester,
      RealmExpansion(
        title: const Text('Opening'),
        children: [RealmTile(title: const Text('Lights'), onPressed: () {})],
      ),
    );
    Finder lights() => find.text('Lights', skipOffstage: false);
    expect(lights(), findsNothing);
    await tester.tap(find.text('Opening'));
    await tester.pumpAndSettle();
    expect(lights(), findsOneWidget);
    await tester.tap(find.text('Opening'));
    await tester.pumpAndSettle();
    expect(lights(), findsNothing);
  });

  testWidgets('the chosen segment again is no new choice', (tester) async {
    final chosen = <int>[];
    await pump(
      tester,
      RealmSegments<int>(
        selected: 1,
        onSelected: chosen.add,
        segments: const [
          RealmSegment(value: 1, child: Text('Day')),
          RealmSegment(value: 2, child: Text('Week')),
        ],
      ),
    );
    await tester.tap(find.text('Day'));
    expect(chosen, isEmpty);
    await tester.tap(find.text('Week'));
    expect(chosen, [2]);
  });

  testWidgets('two cards are heard one by one', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      const Column(
        children: [
          RealmCard(child: Text('Table 1')),
          RealmCard(child: Text('Table 2')),
        ],
      ),
    );
    expect(
      tester.getSemantics(find.text('Table 1')),
      isSemantics(label: 'Table 1'),
    );
    expect(
      tester.getSemantics(find.text('Table 2')),
      isSemantics(label: 'Table 2'),
    );
    semantics.dispose();
  });

  testWidgets('a bar fills the width that there is', (tester) async {
    for (final value in [0.5, null]) {
      await pump(tester, RealmProgressBar(value: value));
      expect(tester.getSize(find.byType(RealmProgressBar)).width, 400);
    }
  });

  testWidgets('a bar fills up from where people start to read', (tester) async {
    for (final (direction, left) in [
      (TextDirection.ltr, 0.0),
      (TextDirection.rtl, 200.0),
    ]) {
      await pump(
        tester,
        Directionality(
          textDirection: direction,
          child: const RealmProgressBar(value: 0.5),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(RealmProgressBar),
          matching: find.byType(CustomPaint),
        ),
        paints..something((method, arguments) {
          return method == #drawRRect &&
              (arguments.first as RRect).left == left;
        }),
      );
    }
  });

  testWidgets('a long list in a dialog scrolls to its end above the keyboard', (
    tester,
  ) async {
    var picked = -1;
    await pump(
      tester,
      Builder(
        builder: (context) => RealmButton(
          child: const Text('Open'),
          onPressed: () => showRealmDialog<void>(
            context: context,
            builder: (context) => RealmDialog(
              title: const Text('Choose'),
              scrolls: false,
              fillsWidth: true,
              content: SizedBox(
                height: 480,
                child: ListView.builder(
                  itemCount: 60,
                  itemBuilder: (context, index) => RealmTile(
                    title: Text('Item $index'),
                    onPressed: () => picked = index,
                  ),
                ),
              ),
              actions: [
                RealmButton(onPressed: () {}, child: const Text('Cancel')),
              ],
            ),
          ),
        ),
      ),
    );
    tester.view
      ..physicalSize = const Size(360, 640)
      ..viewInsets = const FakeViewPadding(bottom: 250);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, -4000), 8000);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Item 59'));
    expect(picked, 59);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
  });
}
