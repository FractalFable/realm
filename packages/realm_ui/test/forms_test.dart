import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

Future<void> pump(
  WidgetTester tester,
  Widget child, {
  Locale? locale,
  Size size = const Size(400, 800),
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RealmApp(
      title: 'Example Venue',
      locale: locale,
      supportedLocales: [?locale, const Locale('en')],
      home: Center(child: child),
    ),
  );
  await tester.pump();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a dialog keeps its buttons in sight and gives an answer', (
    tester,
  ) async {
    late BuildContext page;
    await pump(
      tester,
      Builder(
        builder: (context) {
          page = context;
          return const SizedBox.shrink();
        },
      ),
      size: const Size(320, 480),
    );
    final answer = showRealmDialog<bool>(
      context: page,
      canDismiss: false,
      builder: (context) => RealmDialog(
        title: const Text('Sure?'),
        content: Text('Long text. ' * 200),
        actions: [
          RealmButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(2, 2)); // Next to it.
    await tester.pumpAndSettle();
    await tap(tester, find.text('Yes'));
    expect(await answer, isTrue);
  });

  testWidgets('a dialog can hold a list', (tester) async {
    await pump(tester, const Text('Page'));
    showRealmDialog<void>(
      context: tester.element(find.text('Page')),
      builder: (_) => RealmDialog(
        title: const Text('Which one?'),
        fillsWidth: true,
        content: ListView(shrinkWrap: true, children: const [Text('This')]),
        actions: const [],
      ),
    ).ignore();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('This'), findsOneWidget);
  });

  testWidgets('a sheet and a page stay above the keyboard', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, const Text('Page'));
    final page = tester.element(find.text('Page'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    Widget content(BuildContext context) => Column(
      mainAxisSize: .min,
      children: [
        for (var i = 0; i < 40; i++) Text('Line $i'),
        RealmButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Save'),
        ),
      ],
    );
    showRealmSheet<void>(
      context: page,
      label: 'All lines',
      builder: content,
    ).ignore();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('All lines'), findsOneWidget);
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Save')).bottom, lessThan(500));
    await tap(tester, find.text('Save'));
    expect(find.text('Save'), findsNothing);

    showRealmPage<void>(
      context: page,
      builder: (context) => Column(
        children: [
          const Spacer(),
          RealmButton(
            onPressed: () => Navigator.pop(context),
            child: Text('${MediaQuery.viewInsetsOf(context).bottom}'),
          ),
        ],
      ),
    ).ignore();
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('0.0')).bottom, lessThan(500));
    await tap(tester, find.text('0.0'));
    expect(find.text('0.0'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a toast replaces the last one, and leaves', (tester) async {
    await pump(tester, const Text('Page'));
    final toasts = RealmToasts.of(tester.element(find.text('Page')))
      ..show('First');
    await tester.pumpAndSettle();
    toasts.show('Second');
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
    toasts.show('Third');
    await tester.pumpWidget(const SizedBox()); // The app is gone.
    toasts.show('Fourth');
  });
}
