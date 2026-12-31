import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const words = GameWords();

  test('knows the words in brackets from the names of cards', () {
    for (final timing in [
      'On Play',
      'On KO',
      'On K.O.',
      'On Block',
      "On Opponent's Attack",
      "On Your Opponent's Attack",
      'When Attacking',
      'When Attacked',
      'Activate: Main',
      'Activate Main',
      'Main',
      'Your Turn',
      "Opponent's Turn",
      'Start of Game',
      'Start of Turn',
      'End of Turn',
      'End of Your Turn',
      "End of Opponent's Turn",
    ]) {
      expect(EffectSign.of(timing, words), EffectSign.timing, reason: timing);
    }
    for (final (label, sign) in [
      ('Once Per Turn', EffectSign.limit),
      ('Rush', EffectSign.keyword),
      ('Rush: Character', EffectSign.keyword),
      ('Double Attack', EffectSign.keyword),
      ('Evasive', EffectSign.keyword),
      ('Steadfast', EffectSign.keyword),
      ('Banish', EffectSign.keyword),
      ('Counter', EffectSign.counter),
      ('Trigger', EffectSign.trigger),
      ('Energy x2', EffectSign.energy),
      ('Example Giant', null),
      ('Mainland', null),
      ('On the Run', null),
      ('Overturn', null),
    ]) {
      expect(EffectSign.of(label, words), sign, reason: label);
    }
  });

  test('what has to be paid is apart from the effect', () {
    List<String> costs(String text) {
      final parts = effectParts(text);
      expect(parts.map((part) => part.text).join(), text);
      return [
        for (final part in parts)
          if (part.isCost) part.text.trim(),
      ];
    }

    expect(costs(' You may rest 2 cards: K.O. up to 1 Character.'), [
      'You may rest 2 cards:',
    ]);
    expect(
      costs(
        ' You may K.O. 1 of your Characters: Draw 1 card. '
        'Then, if you have 2 or less cards, draw 1 card.',
      ),
      ['You may K.O. 1 of your Characters:'],
    );
    expect(costs(' Draw 1 card, and trash 1 card.'), isEmpty);
    expect(costs(' Draw 1 card.\nLucky Hat: +1000 power.'), ['Lucky Hat:']);
    expect(
      costs('[Activate: Main] [Once Per Turn] You may rest 1 card: Draw.'),
      ['You may rest 1 card:'],
    );
    // Words in brackets are a part of the sentence around them.
    expect(costs('[On Play] You may trash [A.B, C: D] or [Rush]: Draw.'), [
      'You may trash [A.B, C: D] or [Rush]:',
    ]);
    // Printed cards have these like the rest.
    expect(
      costs('[On Play] If you have [A.B, C: D] or [Rush], draw.'),
      isEmpty,
    );
    expect(costs('[On Play] Choose one: Draw 1 card.'), isEmpty);
    expect(costs('It has [Rush]. Then, draw 1 card.'), isEmpty);
    expect(costs('. Draw 1 card ... [Rush'), isEmpty);
    expect(costs('[Blocker] (It blocks.)\n[On Play] Pay 1: Draw.'), ['Pay 1:']);
    expect(costs(''), isEmpty);
  });

  test('a list has a line for each effect, and its first one is no cost', () {
    List<(String, bool)> lines(String text) {
      final spans = effectSpans(text, words: words, style: const TextStyle());
      return [
        for (final span in spans.whereType<TextSpan>())
          (span.text!, span.style?.fontWeight == .w800),
      ];
    }

    expect(
      lines('Apply each of these by power: • With 5000, draw. • Else, rest.'),
      [
        ('Apply each of these by power:', false),
        ('\n', false),
        ('• With 5000, draw.', false),
        ('\n', false),
        ('• Else, rest.', false),
      ],
    );
    // What is paid for the choice still is.
    expect(lines('You may rest 1 card: Choose one: • Draw.\n• Rest.'), [
      ('You may rest 1 card:', true),
      (' Choose one:', false),
      ('\n', false),
      ('• Draw.', false),
      ('\n', false),
      ('• Rest.', false),
    ]);
  });

  test('a keyword is beside the text only if the text has no sign of it', () {
    List<String> beside(
      String text, [
      Set<CardKeyword> keywords = const {.rush, .blocker},
    ]) => keywordsBesideText(
      CardDefinition(
        id: 'TST-001',
        name: 'Example Giant',
        type: .character,
        colors: const {.red},
        cost: 1,
        power: 1000,
        keywords: keywords,
        effectText: text,
      ),
      words,
    );
    expect(beside(''), ['Rush', 'Blocker']);
    expect(beside('[blocker] (It blocks.)'), ['Rush']);
    expect(beside('[Rush]\n[Blocker]'), isEmpty);
    expect(beside('A blocker can rush.'), ['Rush', 'Blocker']);
    expect(beside('[Rush: Character]', {.rushCharacters}), isEmpty);
    expect(beside('[Rush: Character]', {.rush}), isEmpty);
    expect(beside('[Rush]', {.rushCharacters}), ['Rush: Characters']);
  });

  // White on orange is what printed cards have. The letters are bold, for which
  // 3 is enough.
  test('every contrast is enough to read it', () {
    for (final sign in EffectSign.values) {
      final a = sign.background.computeLuminance() + 0.05;
      final b = sign.foreground.computeLuminance() + 0.05;
      expect(a > b ? a / b : b / a, greaterThan(3), reason: sign.name);
    }
  });

  testWidgets('the brackets are gone where there is a sign', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: .ltr,
        child: EffectText(
          '[On Play] You may rest 1 card: Play [Example Giant].',
          words: words,
          style: TextStyle(fontSize: 10),
        ),
      ),
    );
    expect(find.text('On Play'), findsOneWidget);
    expect(find.textContaining('Play [Example Giant].'), findsOneWidget);
    final text = tester.widget<Text>(find.textContaining('Example Giant'));
    final bold = [
      for (final span in (text.textSpan! as TextSpan).children!)
        if (span is TextSpan && span.style?.fontWeight == .w800) span.text,
    ];
    expect(bold, ['You may rest 1 card:']);
  });

  Future<List<TextSpan>> plainSpans(WidgetTester tester, String text) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: .ltr,
        child: EffectText(
          text,
          words: words,
          style: const TextStyle(fontSize: 10),
        ),
      ),
    );
    final shown = tester.widget<Text>(
      find
          .descendant(of: find.byType(EffectText), matching: find.byType(Text))
          .first,
    );
    return [
      for (final span in (shown.textSpan! as TextSpan).children!)
        if (span is TextSpan) span,
    ];
  }

  testWidgets('what only explains a keyword is slanted', (tester) async {
    for (final (text, slanted) in [
      (
        '[Rush] (It can attack at once.)\nDraw 1.',
        ['(It can attack at once.)'],
      ),
      (
        'Energy -1 (You may return 1. Then, it is active.): Draw 1.',
        ['(You may return 1. Then, it is active.)'],
      ),
      ('[Blocker] (Rest it. It blocks.) Draw.', ['(Rest it. It blocks.)']),
      ('Play Example Giant (EX01-002) (Old Example Giant).', <String>[]),
    ]) {
      final spans = await plainSpans(tester, text);
      expect(
        [
          for (final span in spans)
            if (span.style?.fontStyle == .italic) span.text,
        ].join(),
        slanted.join(),
        reason: text,
      );
      expect(
        spans.map((span) => span.text).join(),
        text.replaceAll(RegExp(r'\[(Rush|Blocker)\]'), ''),
      );
    }
  });

  testWidgets('a trigger has its sign once, and all of its text at any size', (
    tester,
  ) async {
    for (final text in [
      '[Trigger] Play this card, and draw 1 card for each of the others.',
      'Play this card, and draw 1 card for each of the others.',
    ]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: .linear(scale)),
            child: Directionality(
              textDirection: .ltr,
              child: Align(
                alignment: .topLeft,
                child: SizedBox(
                  width: 180,
                  child: TriggerText(
                    text,
                    words: words,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Trigger'), findsOneWidget);
        expect(find.textContaining('[Trigger]'), findsNothing);
        final bar = tester.getRect(find.byType(TriggerText));
        final sign = tester.getRect(find.text('Trigger'));
        expect(bar.contains(sign.topLeft), isTrue);
        expect(bar.contains(sign.bottomRight), isTrue);
      }
    }
  });

  testWidgets('a trigger with few lines ends on its bar', (tester) async {
    Future<double> heightWith(int? maxLines) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: Align(
            alignment: .topLeft,
            child: SizedBox(
              width: 180,
              child: TriggerText(
                'Draw 1 card. ' * 20,
                words: words,
                maxLines: maxLines,
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Trigger'), findsOneWidget);
      return tester.getSize(find.byType(TriggerText)).height;
    }

    expect(await heightWith(2), lessThan(60));
    expect(await heightWith(null), greaterThan(200));
  });
}
