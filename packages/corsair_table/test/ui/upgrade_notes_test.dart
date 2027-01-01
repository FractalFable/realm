import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/card_preview.dart';
import 'package:corsair_table/src/ui/upgrade_notes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  CardDefinition card({String effectText = 'It is very large.'}) =>
      CardDefinition(
        id: 'TST-001',
        name: 'Beacon Keeper',
        type: .character,
        colors: const {.blue},
        cost: 4,
        power: 5000,
        effectText: effectText,
        triggerText: 'Draw 1 card.',
      );
  final draw = standardUpgrades.firstWhere((upgrade) => upgrade.id == 'draw');
  final power = standardUpgrades.firstWhere((upgrade) => upgrade.id == 'power');

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Brightness brightness = .light,
  }) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: brightness == .light ? 0xFF00695C : 0xFF6B2D5C,
        ),
        brightness: brightness,
        home: RealmPage(child: Center(child: child)),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  for (final brightness in Brightness.values) {
    testWidgets('the details have each upgrade below its name, $brightness', (
      tester,
    ) async {
      await pump(
        tester,
        Builder(
          builder: (context) => RealmButton(
            onPressed: () => showCardInspectorDialog(
              context,
              definition: upgradedCard(card(), [draw, power]),
              words: const GameWords(),
            ),
            child: const Text('Open'),
          ),
        ),
        brightness: brightness,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('It is very large.'), findsOneWidget);
      final notes = find.byType(UpgradeNotes);
      for (final upgrade in [draw, power]) {
        final name = find.descendant(
          of: notes,
          matching: find.text(upgrade.name),
        );
        final text = find.descendant(
          of: notes,
          matching: find.text(upgrade.text),
        );
        expect(
          tester.getRect(text).top,
          greaterThan(tester.getRect(name).bottom),
        );
      }
    });
  }

  testWidgets('a card without upgrades has no part for them', (tester) async {
    await pump(
      tester,
      CardPreview(
        card: PreviewedCard(definition: card(), words: const GameWords()),
        artWidth: null,
        readingWidth: 300,
      ),
    );
    expect(find.text('It is very large.'), findsOneWidget);
    expect(find.byType(UpgradeNotes), findsNothing);
  });

  testWidgets('the large card explains Taunt only while it has it', (
    tester,
  ) async {
    for (final granted in const <Set<CardKeyword>>[
      {.drawsAttacks, .rush},
      {.rush},
    ]) {
      await pump(
        tester,
        CardPreview(
          card: PreviewedCard(
            definition: card(),
            words: const GameWords(),
            grantedKeywords: granted,
          ),
          artWidth: null,
          readingWidth: 300,
        ),
      );
      final isShown = granted.contains(CardKeyword.drawsAttacks);
      expect(find.text(isShown ? '+Taunt · +Rush' : '+Rush'), findsOneWidget);
      expect(
        find.textContaining('only cards with Taunt'),
        isShown ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('a card with no text of its own shows only the upgrade', (
    tester,
  ) async {
    await pump(
      tester,
      CardPreview(
        card: PreviewedCard(
          definition: upgradedCard(card(effectText: ''), [draw]),
          words: const GameWords(),
        ),
        artWidth: null,
        readingWidth: 300,
      ),
    );
    expect(find.text(''), findsNothing);
    expect(find.text(draw.text), findsOneWidget);
  });

  testWidgets('a short text marks the names of the upgrades', (tester) async {
    await pump(
      tester,
      BriefCardText(
        card: upgradedCard(card(), [draw, power]),
        words: const GameWords(),
        before: 'Beacon Keeper',
        after: 'The end.',
        separator: ' · ',
        style: const TextStyle(fontSize: 14),
      ),
    );
    final text = tester.widget<RichText>(find.byType(RichText)).text;
    expect(
      text.toPlainText().replaceAll('\u00A0', ''),
      'Beacon Keeper · It is very large. · ${draw.name}: ${draw.text} · '
      '${power.name}: ${power.text} · The end.',
    );
    final marked = <String>[];
    text.visitChildren((span) {
      if (span is TextSpan && span.style?.backgroundColor != null) {
        marked.add(span.text!.replaceAll('\u00A0', ''));
      }
      return true;
    });
    expect(marked, ['${draw.name}:', '${power.name}:']);
  });
}
