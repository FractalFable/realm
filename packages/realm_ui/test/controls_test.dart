import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

// Contrast, sizes, and labels for all brands are tested in apps/realm_gallery.
Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  RealmApp(
    title: 'Example Venue',
    home: Center(child: child),
  ),
);

class _WordsDelegate extends LocalizationsDelegate<String> {
  const _WordsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<String> load(Locale locale) =>
      SynchronousFuture('Hello in ${locale.languageCode}');

  @override
  bool shouldReload(_WordsDelegate old) => false;
}

void main() {
  testWidgets('copies lines as lines, and leaves out controls', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await pump(
      tester,
      RealmSelectionArea(
        child: Column(
          mainAxisSize: .min,
          children: [
            const Text('+4 Lantern (EX01-004)'),
            const Text('−4 Anchor (EX01-009)'),
            RealmButton(onPressed: () {}, child: const Text('Save')),
            const Row(
              mainAxisSize: .min,
              crossAxisAlignment: .end,
              spacing: 8,
              // A small text next to the foot of a tall one is on its line.
              children: [
                Text('Wins', style: TextStyle(fontSize: 60)),
                Text('63%', style: TextStyle(fontSize: 12)),
              ],
            ),
            const Row(
              mainAxisSize: .min,
              spacing: 8,
              children: [
                Text('Total', style: TextStyle(fontSize: 60)),
                Column(children: [Text('12 cards'), Text('4 Leaders')]),
              ],
            ),
          ],
        ),
      ),
    );
    // Texts join the area after the first frame.
    await tester.pump();
    await tester.longPress(find.text('Wins'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(
      copied,
      '+4 Lantern (EX01-004)\n−4 Anchor (EX01-009)\nWins 63%\n'
      'Total 12 cards\n4 Leaders',
    );
  });

  testWidgets('a control works by tap, Enter, and Space', (tester) async {
    var presses = 0;
    await pump(
      tester,
      RealmButton(
        autofocus: true,
        onPressed: () => presses++,
        child: const Text('Send'),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(presses, 3);
  });

  testWidgets('a right click does its own thing, and is heard', (tester) async {
    final done = <String>[];
    await pump(
      tester,
      PressListener(
        onPress: () => done.add('sound'),
        child: RealmPressable(
          onPressed: () => done.add('left'),
          onSecondaryPressed: () => done.add('right'),
          child: const Text('Card'),
        ),
      ),
    );
    await tester.tap(find.text('Card'), buttons: kSecondaryButton);
    expect(done, ['sound', 'right']);
    await tester.tap(find.text('Card'));
    expect(done, ['sound', 'right', 'sound', 'left']);
  });

  testWidgets('a control without an action is off, and says so', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      const Column(
        mainAxisSize: .min,
        children: [
          RealmButton(onPressed: null, child: Text('Send')),
          RealmChip(selected: true, onSelected: null, child: Text('Milk')),
          RealmSwitchTile(title: Text('Events'), value: true, onChanged: null),
        ],
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.tap(find.text('Send'));
    expect(
      tester.getSemantics(find.text('Send')),
      matchesSemantics(label: 'Send', isButton: true, hasEnabledState: true),
    );
    expect(
      tester.getSemantics(find.text('Milk')),
      matchesSemantics(
        label: 'Milk',
        isButton: true,
        hasEnabledState: true,
        hasSelectedState: true,
        isSelected: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Events')),
      matchesSemantics(
        label: 'Events',
        hasEnabledState: true,
        hasToggledState: true,
        isToggled: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('a button that is only an icon has its name', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      RealmIconButton(
        icon: const Icon(RealmIcons.edit),
        tooltip: 'Edit',
        onPressed: () {},
      ),
    );
    expect(
      tester.getSemantics(find.byType(RealmIconButton)),
      matchesSemantics(
        tooltip: 'Edit',
        isButton: true,
        isEnabled: true,
        hasEnabledState: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    await tester.longPress(find.byType(RealmIconButton));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Edit'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Edit'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a control that goes off while it is held is not stuck', (
    tester,
  ) async {
    var states = <WidgetState>{};
    Future<void> show({required bool isOn}) => pump(
      tester,
      RealmPressable.builder(
        onPressed: isOn ? () {} : null,
        builder: (_, now) {
          states = now;
          return const SizedBox.square(dimension: 48);
        },
      ),
    );
    await show(isOn: true);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(RealmPressable)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(states, contains(WidgetState.pressed));
    await show(isOn: false);
    await finger.up();
    await show(isOn: true);
    expect(states, isNot(contains(WidgetState.pressed)));
  });

  testWidgets('the focus ring has the colors of the app', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = .dark;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await pump(
      tester,
      RealmButton(onPressed: () {}, child: const Text('Send')),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final colors = RealmStyle.neutral(brightness: .dark).colors;
    expect(
      find.byKey(const ValueKey('realm_focus_ring')),
      paints
        ..rrect(color: colors.surface)
        ..rrect(color: colors.ink),
    );
  });

  testWidgets('the app loads its own words', (tester) async {
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Venue',
        localizationsDelegates: const [_WordsDelegate()],
        home: Builder(
          builder: (context) =>
              Text(Localizations.of<String>(context, String)!),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Hello in en'), findsOneWidget);
  });

  testWidgets('a switch has its name, and works with the keyboard', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var isOn = false;
    await pump(
      tester,
      StatefulBuilder(
        builder: (_, setState) => RealmSwitch(
          label: 'Events',
          value: isOn,
          onChanged: (value) => setState(() => isOn = value),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(isOn, isTrue);
    expect(
      tester.getSemantics(find.byType(RealmSwitch)),
      matchesSemantics(
        label: 'Events',
        hasEnabledState: true,
        isEnabled: true,
        hasToggledState: true,
        isToggled: true,
        isFocusable: true,
        isFocused: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    await pump(
      tester,
      const RealmSwitch(label: 'Events', value: true, onChanged: null),
    );
    expect(
      tester.getSemantics(find.byType(RealmSwitch)),
      matchesSemantics(
        label: 'Events',
        hasEnabledState: true,
        hasToggledState: true,
        isToggled: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('segments say which one is chosen, also while they are off', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    int? chosen;
    Future<void> show({required bool isOn}) => pump(
      tester,
      RealmSegments<int>(
        segments: const [
          RealmSegment(value: 1, child: Text('Day')),
          RealmSegment(value: 7, child: Text('Week')),
        ],
        selected: 7,
        onSelected: isOn ? (days) => chosen = days : null,
      ),
    );
    await show(isOn: false);
    await tester.tap(find.text('Day'));
    expect(chosen, isNull);
    expect(
      tester.getSemantics(find.text('Week')),
      matchesSemantics(
        label: 'Week',
        isButton: true,
        hasEnabledState: true,
        hasSelectedState: true,
        isSelected: true,
      ),
    );
    await show(isOn: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(chosen, 1);
    semantics.dispose();
  });

  testWidgets('a card works with the keyboard, and says it is chosen', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var presses = 0;
    await pump(
      tester,
      RealmCard(onPressed: () => presses++, child: const Text('Table 4')),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 1);
    await pump(tester, const RealmCard(selected: true, child: Text('Table 4')));
    expect(
      tester.getSemantics(find.text('Table 4')),
      matchesSemantics(
        label: 'Table 4',
        hasSelectedState: true,
        isSelected: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('the arrow keys choose in a radio group', (tester) async {
    String? size = 'Small';
    await pump(
      tester,
      StatefulBuilder(
        builder: (_, setState) => RadioGroup<String>(
          groupValue: size,
          onChanged: (value) => setState(() => size = value),
          child: const Column(
            mainAxisSize: .min,
            children: [
              RealmRadioTile(value: 'Small', title: Text('Small')),
              RealmRadioTile(value: 'Large', title: Text('Large')),
            ],
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(size, 'Large');
  });

  testWidgets('an open row closes again', (tester) async {
    await pump(
      tester,
      const RealmExpansion(title: Text('More'), children: [Text('Here')]),
    );
    final semantics = tester.ensureSemantics();
    Matcher row({required bool isOpen}) => matchesSemantics(
      label: 'More',
      isButton: true,
      isEnabled: true,
      hasEnabledState: true,
      isFocusable: true,
      hasTapAction: true,
      hasFocusAction: true,
      hasExpandedState: true,
      isExpanded: isOpen,
    );
    expect(tester.getSemantics(find.text('More')), row(isOpen: false));
    expect(find.text('Here'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Here'), findsOneWidget);
    expect(tester.getSemantics(find.text('More')), row(isOpen: true));
    semantics.dispose();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Here'), findsNothing);
  });

  testWidgets('an app without pages shows its look and has no navigator', (
    tester,
  ) async {
    await tester.pumpWidget(
      RealmApp.still(
        still: RealmPage(
          child: Center(
            child: RealmButton(onPressed: () {}, child: const Text('Again')),
          ),
        ),
      ),
    );
    expect(find.text('Again'), findsOneWidget);
    expect(find.byType(Navigator), findsNothing);
  });

  testWidgets('a dialog is wide enough for its buttons side by side', (
    tester,
  ) async {
    await pump(
      tester,
      RealmDialog(
        title: const Text('Sure?'),
        content: const Text('Yes?'),
        actions: [
          RealmButton.quiet(onPressed: () {}, child: const Text('Keep it all')),
          RealmButton(onPressed: () {}, child: const Text('Throw away')),
        ],
      ),
    );
    expect(
      tester.getCenter(find.text('Keep it all')).dy,
      tester.getCenter(find.text('Throw away')).dy,
    );
  });

  testWidgets('a slider follows the finger, the keys, and screen readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var step = 2;
    await pump(
      tester,
      SizedBox(
        width: 124,
        child: StatefulBuilder(
          builder: (_, setState) => RealmSlider(
            label: 'Step',
            value: step,
            max: 5,
            onChanged: (value) => setState(() => step = value),
          ),
        ),
      ),
    );
    final slider = find.byType(RealmSlider);
    final left = tester.getTopLeft(slider) + const Offset(12, 24);
    await tester.tapAt(left + const Offset(80, 0));
    await tester.pump();
    expect(step, 4);
    await tester.dragFrom(left + const Offset(80, 0), const Offset(-300, 0));
    await tester.pump();
    expect(step, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft); // Not below 0.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(step, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    expect(step, 5);
    expect(
      tester.getSemantics(slider),
      isSemantics(
        label: 'Step',
        value: '5',
        isSlider: true,
        isEnabled: true,
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    tester.semantics.decrease(find.semantics.byLabel('Step'));
    await tester.pump();
    expect(step, 4);
    semantics.dispose();
  });

  testWidgets('a tap on a flag of a slider chooses its number exactly', (
    tester,
  ) async {
    int? chosen;
    await pump(
      tester,
      SizedBox(
        width: 124,
        child: RealmSlider(
          label: 'Step',
          value: 0,
          max: 200,
          marks: const [0, 100, 106],
          onChanged: (value) => chosen = value,
        ),
      ),
    );
    final slider = tester.getTopLeft(find.byType(RealmSlider));
    // Two numbers are one pixel. The flag that is closer counts.
    await tester.tapAt(slider + const Offset(12 + 52, 8));
    expect(chosen, 106);
    await tester.tapAt(slider + const Offset(12 + 48, 8));
    expect(chosen, 100);
    // Beside the flags, and on the line below them.
    await tester.tapAt(slider + const Offset(12 + 80, 8));
    expect(chosen, 160);
    await tester.tapAt(slider + const Offset(12 + 48, 30));
    expect(chosen, 96);
  });

  testWidgets('tabs open a page when it is needed, and keep it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final built = <String>[];
    Widget page(String name) => Builder(
      builder: (_) {
        built.add(name);
        return RealmTextField(label: name);
      },
    );
    await pump(
      tester,
      RealmTabs(
        tabs: [
          RealmTab(label: 'One', child: page('First')),
          RealmTab(label: 'Two', child: page('Second')),
        ],
      ),
    );
    expect(built, ['First']);
    await tester.enterText(find.byType(RealmTextField), 'Kept');
    await tester.tap(find.text('Two'));
    await tester.pumpAndSettle();
    expect(built, contains('Second'));
    expect(find.text('Kept'), findsNothing);
    expect(
      tester.getSemantics(find.text('Two')),
      isSemantics(
        label: 'Two',
        isSelected: true,
        hasTapAction: true,
        role: SemanticsRole.tab,
      ),
    );
    await tester.tap(find.text('One'));
    await tester.pumpAndSettle();
    expect(find.text('Kept'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a bar of nothing is empty', (tester) async {
    await pump(
      tester,
      const RealmProgressBar(value: 0 / 0, semanticsLabel: 'Keg'),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSemantics(find.byType(RealmProgressBar)),
      isSemantics(label: 'Keg', value: '0%'),
    );
  });

  testWidgets('a badge hides without a number, and stays short', (
    tester,
  ) async {
    await pump(tester, const RealmBadge(count: 0, child: Text('Orders')));
    expect(find.text('0'), findsNothing);
    await pump(tester, const RealmBadge(count: 120, child: Text('Orders')));
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('the app follows the device to the dark', (tester) async {
    late RealmStyle style;
    await pump(
      tester,
      Builder(
        builder: (context) {
          style = RealmStyle.of(context);
          return const SizedBox.shrink();
        },
      ),
    );
    expect(style, RealmStyle.neutral());
    tester.platformDispatcher.platformBrightnessTestValue = .dark;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pump();
    expect(style, RealmStyle.neutral(brightness: .dark));
  });

  testWidgets('a listener hears every press, but none on what is off', (
    tester,
  ) async {
    final heard = <String>[];
    await tester.pumpWidget(
      PressListener(
        onPress: () => heard.add('press'),
        child: RealmApp(
          title: 'Example Venue',
          home: Column(
            children: [
              RealmButton(
                onPressed: () => heard.add('on'),
                autofocus: true,
                child: const Text('On'),
              ),
              const RealmButton(onPressed: null, child: Text('Off')),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('On'));
    await tester.tap(find.text('Off'));
    expect(heard, ['press', 'on']);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(heard, ['press', 'on', 'press', 'on']);
  });

  testWidgets('a control works also when its listener fails', (tester) async {
    var isPressed = false;
    await tester.pumpWidget(
      PressListener(
        onPress: () => throw StateError('no sound'),
        child: RealmApp(
          title: 'Example Venue',
          home: RealmButton(
            onPressed: () => isPressed = true,
            child: const Text('On'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('On'));
    expect(tester.takeException(), isStateError);
    expect(isPressed, isTrue);
  });
}
