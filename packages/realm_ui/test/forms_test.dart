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
      home: RealmPage(child: Center(child: child)),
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
    testWidgets('without a frame, only screen readers get the name', (
      tester,
    ) async {
      var text = '';
      await pump(
        tester,
        RealmTextField(
          label: 'Title',
          hint: 'Untitled',
          isPlain: true,
          onChanged: (value) => text = value,
        ),
      );
      expect(find.text('Title'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('^Title')), findsOneWidget);
      expect(find.text('Untitled'), findsOneWidget);
      expect(tester.getSize(find.byType(RealmTextField)).height, 48);
      await tester.enterText(find.byType(RealmTextField), 'Shopping');
      await tester.pump();
      expect(text, 'Shopping');
      expect(find.text('Untitled'), findsNothing);
    });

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

  testWidgets('arrows move in a menu in a browser too', (tester) async {
    final semantics = tester.ensureSemantics();
    int? picked;
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        // What Flutter does with the arrows in a browser.
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowDown): ScrollIntent(
            direction: .down,
          ),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
        home: Center(
          child: RealmMenuButton<int>(
            tooltip: 'More',
            options: const [
              RealmOption(value: 1, child: Text('First')),
              RealmOption(value: 2, locale: Locale('sl'), child: Text('Drugi')),
            ],
            onSelected: (value) => picked = value,
          ),
        ),
      ),
    );
    await tap(tester, find.byType(RealmMenuButton<int>));
    expect(
      tester.getSemantics(find.text('Drugi')).getSemanticsData().locale,
      const Locale('sl'),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, 2);
    semantics.dispose();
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

  testWidgets('a page that was opened goes back', (tester) async {
    await pump(tester, const Text('First'), locale: const Locale('sl'));
    final navigator = Navigator.of(tester.element(find.text('First')));
    expect(find.byType(RealmBackButton), findsNothing);
    navigator
        .push(
          RealmPageRoute<void>(
            builder: (_) => const RealmPage(
              topBar: RealmTopBar(title: Text('Second')),
              child: SizedBox.shrink(),
            ),
          ),
        )
        .ignore();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Second'), findsOneWidget);
    await tap(tester, find.byTooltip('Nazaj'));
    expect(find.text('Second'), findsNothing);
  });

  testWidgets('a page and its rail stay clear of the edges and the keyboard', (
    tester,
  ) async {
    final picked = <int>[];
    late MediaQueryData media;
    tester.view
      ..physicalSize = const Size(800, 400)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(left: 40, right: 40, top: 20)
      ..viewInsets = const FakeViewPadding(bottom: 100);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Venue',
        home: RealmPage(
          child: Row(
            children: [
              RealmNavRail(
                destinations: const [
                  RealmDestination(icon: Icon(RealmIcons.leaf), label: 'One'),
                  RealmDestination(icon: Icon(RealmIcons.scroll), label: 'Two'),
                ],
                selected: 0,
                onSelected: picked.add,
              ),
              Expanded(
                child: Builder(
                  builder: (context) {
                    media = MediaQuery.of(context);
                    return const SizedBox.expand(key: ValueKey('content'));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final rect = tester.getRect(find.byKey(const ValueKey('content')));
    expect((rect.top, rect.right, rect.bottom), (20, 760, 300));
    expect(tester.getRect(find.byType(RealmNavRail)).left, 40);
    expect(
      (media.padding, media.viewInsets),
      (EdgeInsets.zero, EdgeInsets.zero),
    );
    await tap(tester, find.text('Two'));
    expect(picked, [1]);
  });

  group('showRealmDatePicker', () {
    Future<({Future<DateTime?> day})> open(
      WidgetTester tester, {
      DateTime? initial,
      Locale? locale,
    }) async {
      await pump(tester, const Text('Page'), locale: locale);
      final day = showRealmDatePicker(
        context: tester.element(find.text('Page')),
        first: DateTime(2026, 11, 10),
        last: DateTime(2027, 2, 3),
        initial: initial,
      );
      await tester.pumpAndSettle();
      return (day: day);
    }

    Finder key(String name) => find.byKey(ValueKey('realm_date_picker$name'));

    testWidgets('picks a day in another month', (tester) async {
      final (:day) = await open(tester, initial: DateTime(2026, 12, 25, 18));
      expect(find.text('December 2026'), findsOneWidget);
      await tap(tester, key('_next'));
      await tap(tester, key('_next'));
      expect(find.text('February 2027'), findsOneWidget);
      await tap(tester, key('_next')); // There is nothing after it.
      await tap(tester, key('_4')); // Too late.
      await tap(tester, key('_3'));
      await tap(tester, key('_choose'));
      expect(await day, DateTime(2027, 2, 3));
    });

    testWidgets('names its days, with room for a finger on a small phone', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester, initial: DateTime(2026, 12, 25));
      tester.view.physicalSize = const Size(320, 600);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(key('_25')),
        isSemantics(
          label: '25. December 2026',
          isButton: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      expect(tester.getSize(key('_25')).width, greaterThanOrEqualTo(39));
      semantics.dispose();
    });

    testWidgets('starts within what is possible', (tester) async {
      final (:day) = await open(tester, initial: DateTime(2020));
      expect(find.text('November 2026'), findsOneWidget);
      await tap(tester, key('_previous'));
      await tap(tester, key('_choose'));
      expect(await day, DateTime(2026, 11, 10));
    });

    testWidgets('puts the first of the month below its weekday', (
      tester,
    ) async {
      await open(
        tester,
        initial: DateTime(2026, 12, 25),
        locale: const Locale('sl'),
      );
      expect(find.text('december 2026'), findsOneWidget);
      expect(
        tester.getCenter(find.text('1')).dx,
        moreOrLessEquals(tester.getCenter(find.text('tor')).dx, epsilon: 1),
      );
      await tap(tester, find.text('Prekliči'));
    });
  });
}
