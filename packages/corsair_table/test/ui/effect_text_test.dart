import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/src/ui/effect_text.dart';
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

  test('what has to be paid or true is apart from the effect', () {
    List<String> conditions(String text) {
      final parts = effectParts(text);
      expect(parts.map((part) => part.text).join(), text);
      return [
        for (final part in parts)
          if (part.isCondition) part.text.trim(),
      ];
    }

    expect(conditions(' You may rest 2 cards: K.O. up to 1 Character.'), [
      'You may rest 2 cards:',
    ]);
    expect(
      conditions(
        ' You may K.O. 1 of your Characters: Draw 1 card. '
        'Then, if you have 2 or less cards, draw 1 card.',
      ),
      [
        'You may K.O. 1 of your Characters:',
        'Then, if you have 2 or less cards,',
      ],
    );
    expect(conditions(' Draw 1 card, and trash 1 card.'), isEmpty);
    expect(conditions(' Draw 1 card.\nLucky Hat: +1000 power.'), [
      'Lucky Hat:',
    ]);
    expect(
      conditions('[Activate: Main] [Once Per Turn] You may rest 1 card: Draw.'),
      ['You may rest 1 card:'],
    );
    // Words in brackets are a part of the sentence around them.
    expect(conditions('[On Play] If you have [A.B, C: D] or [Rush], draw.'), [
      'If you have [A.B, C: D] or [Rush],',
    ]);
    expect(conditions('It has [Rush]. Then, draw 1 card.'), isEmpty);
    expect(conditions('. Draw 1 card ... [Rush'), isEmpty);
    expect(conditions('[Blocker] (It blocks.)\n[On Play] Pay 1: Draw.'), [
      'Pay 1:',
    ]);
    expect(conditions(''), isEmpty);
  });

  test('every contrast is enough to read it', () {
    for (final sign in EffectSign.values) {
      final a = sign.background.computeLuminance() + 0.05;
      final b = sign.foreground.computeLuminance() + 0.05;
      expect(a > b ? a / b : b / a, greaterThan(4.5), reason: sign.name);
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
}
