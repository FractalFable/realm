import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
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
  group('RealmTextField', () {
    testWidgets('is heard as a field with its name', (tester) async {
      final semantics = tester.ensureSemantics();
      final text = TextEditingController(text: 'Ana');
      addTearDown(text.dispose);
      await pump(tester, RealmTextField(controller: text, label: 'Name'));
      final data = tester.getSemantics(find.byType(EditableText));
      expect(data.rect.height, greaterThanOrEqualTo(48));
      expect(data.label, 'Name');
      expect(data.value, 'Ana');
      expect(data.flagsCollection.isTextField, isTrue);
      semantics.dispose();
    });

    testWidgets('gets the focus from anywhere in its frame', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await pump(
        tester,
        RealmTextField(focusNode: focus, label: 'Name', hint: 'Ana'),
      );
      final frame = tester.getRect(find.byType(RealmTextField));
      await tester.tapAt(frame.topLeft + const Offset(30, 10));
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      expect(find.text('Ana'), findsOneWidget);
      await tester.enterText(find.byType(RealmTextField), 'Bor');
      await tester.pump();
      expect(find.text('Ana'), findsNothing);
    });

    testWidgets('selects with the keyboard and a double tap', (tester) async {
      final text = TextEditingController(text: 'House lager');
      addTearDown(text.dispose);
      await pump(tester, RealmTextField(controller: text, label: 'Name'));
      final at =
          tester.getTopLeft(find.byType(EditableText)) + const Offset(5, 10);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(text.selection.textInside(text.text), 'House');
      expect(find.text('Copy'), findsOneWidget);
    });

    testWidgets('says what is wrong in a form, until it is good', (
      tester,
    ) async {
      final form = GlobalKey<FormState>();
      final text = TextEditingController();
      addTearDown(text.dispose);
      await pump(
        tester,
        Form(
          key: form,
          child: RealmTextField(
            controller: text,
            label: 'Name',
            helper: 'Help',
            validator: (text) => text!.isEmpty ? 'Missing' : null,
          ),
        ),
      );
      expect(find.text('Help'), findsOneWidget);
      expect(form.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Missing'), findsOneWidget);
      expect(find.text('Help'), findsNothing);
      text.text = 'Ana'; // Also what the app itself writes.
      expect(form.currentState!.validate(), isTrue);
      await tester.pump();
      expect(find.text('Missing'), findsNothing);
    });

    testWidgets('goes back to the first text with its form', (tester) async {
      final form = GlobalKey<FormState>();
      final text = TextEditingController(text: 'Lager');
      addTearDown(text.dispose);
      final heard = <String>[];
      await pump(
        tester,
        Form(
          key: form,
          child: RealmTextField(
            controller: text,
            hint: 'Its name',
            onChanged: heard.add,
          ),
        ),
      );
      await tester.enterText(find.byType(RealmTextField), '');
      await tester.pump();
      expect(find.text('Its name'), findsOneWidget);
      form.currentState!.reset();
      await tester.pump();
      expect(text.text, 'Lager');
      expect(heard, ['', 'Lager']);
      expect(find.text('Its name'), findsNothing);
    });

    testWidgets('keeps the focus while people use what is in its frame', (
      tester,
    ) async {
      var presses = 0;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await pump(
        tester,
        RealmTextField(
          label: 'Name',
          focusNode: focus,
          suffix: RealmIconButton(
            icon: const Icon(RealmIcons.close),
            tooltip: 'Clear',
            onPressed: () => presses++,
          ),
        ),
      );
      await tester.enterText(find.byType(RealmTextField), 'Lager');
      await tester.tap(find.byTooltip('Clear'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect((presses, focus.hasFocus), (1, true));
      tester.testTextInput.hide(); // As the back button of a phone does.
      await tester.tap(find.text('Name'));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('takes no more than fits, and nothing while it is off', (
      tester,
    ) async {
      final text = TextEditingController();
      addTearDown(text.dispose);
      await pump(tester, RealmTextField(controller: text, maxLength: 3));
      await tester.enterText(find.byType(RealmTextField), 'Lager');
      expect(text.text, 'Lag');
      await pump(tester, RealmTextField(controller: text, enabled: false));
      await tester.tap(find.byType(RealmTextField), warnIfMissed: false);
      await tester.pump();
      expect(tester.testTextInput.hasAnyClients, isFalse);
    });

    testWidgets('can change its controller and its focus', (tester) async {
      final first = TextEditingController(text: 'one');
      final second = TextEditingController(text: 'two');
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await pump(tester, RealmTextField(controller: first));
      await pump(tester, RealmTextField(controller: second, hint: 'Hint'));
      expect(find.text('two'), findsOneWidget);
      expect(find.text('Hint'), findsNothing);
      second.text = '';
      await tester.pump();
      expect(find.text('Hint'), findsOneWidget);
      second.text = 'two';
      await pump(tester, const RealmTextField());
      await tester.enterText(find.byType(RealmTextField), 'three');
      expect((first.text, second.text), ('one', 'two'));
    });
  });

  group('RealmSelect', () {
    Widget select(ValueChanged<int> onChanged, {int? value}) => RealmSelect(
      label: 'Table',
      value: value,
      options: [
        for (var i = 1; i <= 40; i++)
          RealmOption(value: i, child: Text('Table $i')),
      ],
      onChanged: onChanged,
    );

    testWidgets('picks from a menu, and shows the choice in it', (
      tester,
    ) async {
      final picked = <int>[];
      await pump(tester, select(picked.add, value: 30));
      await tap(tester, find.text('Table 30'));
      final row = find.text('Table 30').last;
      expect(tester.getRect(row).bottom, lessThan(800));
      await tap(tester, find.text('Table 31'));
      expect(picked, [31]);
      expect(find.text('Table 29'), findsNothing);
    });

    testWidgets('works with the keyboard', (tester) async {
      final picked = <int>[];
      await pump(tester, select(picked.add));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(picked, [2]);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Table 1'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Table 1'), findsNothing);
      expect(picked, [2]);
    });

    testWidgets('is heard as a button with its name and choice', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, select((_) {}, value: 3));
      expect(
        tester.getSemantics(find.text('Table 3')),
        isSemantics(label: 'Table\nTable 3', isButton: true),
      );
      semantics.dispose();
    });

    testWidgets('asks for a choice in a form', (tester) async {
      final form = GlobalKey<FormState>();
      int? value;
      await pump(
        tester,
        StatefulBuilder(
          builder: (_, setState) => Form(
            key: form,
            child: RealmSelect<int>(
              value: value,
              options: const [RealmOption(value: 1, child: Text('One'))],
              onChanged: (choice) => setState(() => value = choice),
              validator: (choice) => choice == null ? 'Missing' : null,
            ),
          ),
        ),
      );
      expect(form.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Missing'), findsOneWidget);
      await tap(tester, find.byType(RealmSelect<int>));
      await tap(tester, find.text('One').last);
      expect(form.currentState!.validate(), isTrue);
    });
  });

  testWidgets('a choice can be none, and comes back with its form', (
    tester,
  ) async {
    final form = GlobalKey<FormState>();
    int? value;
    await pump(
      tester,
      Form(
        key: form,
        child: StatefulBuilder(
          builder: (context, setState) => RealmSelect<int?>(
            value: value,
            options: const [
              RealmOption(value: null, child: Text('None')),
              RealmOption(value: 1, child: Text('One')),
            ],
            onChanged: (choice) => setState(() => value = choice),
          ),
        ),
      ),
    );
    await tap(tester, find.text('None'));
    expect(find.byIcon(RealmIcons.check), findsOneWidget);
    await tap(tester, find.text('One'));
    expect(value, 1);
    form.currentState!.reset();
    await tester.pump();
    expect(value, isNull);
    expect(find.text('None'), findsOneWidget);
  });

  testWidgets('a menu stays on the screen in every corner', (tester) async {
    for (final corner in const [
      Alignment.topLeft,
      Alignment.topRight,
      Alignment.bottomLeft,
      Alignment.bottomRight,
    ]) {
      await pump(
        tester,
        Align(
          alignment: corner,
          child: RealmMenuButton<int>(
            tooltip: 'More',
            options: const [
              RealmOption(value: 1, child: Text('First')),
              RealmOption(value: 2, isEnabled: false, child: Text('Second')),
            ],
            onSelected: (_) {},
          ),
        ),
      );
      await tap(tester, find.byType(RealmMenuButton<int>));
      for (final name in const ['First', 'Second']) {
        final rect = tester.getRect(find.text(name));
        expect(
          (Offset.zero & const Size(400, 800)).contains(rect.topLeft),
          isTrue,
        );
        expect(rect.bottom, lessThan(800));
      }
      await tap(tester, find.text('Second')); // Not possible now.
      expect(find.text('First'), findsOneWidget);
      await tester.tapAt(const Offset(200, 400));
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
    }
  });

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
