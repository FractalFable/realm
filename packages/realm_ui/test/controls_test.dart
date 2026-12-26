import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_ui/realm_ui.dart';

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

  testWidgets('a control without an action is off, and says so', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      const Column(
        mainAxisSize: .min,
        children: [RealmButton(onPressed: null, child: Text('Send'))],
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.tap(find.text('Send'));
    expect(
      tester.getSemantics(find.text('Send')),
      matchesSemantics(label: 'Send', isButton: true, hasEnabledState: true),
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
}
