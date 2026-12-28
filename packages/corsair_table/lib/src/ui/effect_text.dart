import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';

/// What a card does, with the look of a printed one: each `[Keyword]` is a small
/// colored sign, and what has to be paid or true is bold.
class const EffectText(
  final String text, {
  required final GameWords words,
  required final TextStyle style,
  final int? maxLines,
  super.key,
}) extends StatelessWidget {
  static final _brackets = RegExp(r'\[([^\]]+)\]');

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var from = 0;
    for (final match in _brackets.allMatches(text)) {
      final label = match[1]!;
      final sign = EffectSign.of(label, words);
      // The names of cards are in brackets, too.
      if (sign == null) {
        continue;
      }
      spans
        ..addAll(_plain(text.substring(from, match.start)))
        ..add(
          WidgetSpan(
            alignment: .middle,
            child: _Sign(sign: sign, label: label, style: style),
          ),
        );
      from = match.end;
    }
    spans.addAll(_plain(text.substring(from)));
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : .ellipsis,
    );
  }

  static List<InlineSpan> _plain(String text) => [
    for (final (:text, :isCondition) in effectParts(text))
      TextSpan(
        text: text,
        style: isCondition ? const TextStyle(fontWeight: .w800) : null,
      ),
  ];
}

// The full stops in "K.O." do not end one.
final _sentence = RegExp(r'(?:[A-Z]\.|\.(?!\s|$)|[^.])+\.?');

final _condition = RegExp(r'^\s*(?:[^:]+:|(?:Then, )?[Ii]f [^,]+,)(?= )');

/// [text] in parts: what has to be paid or true, as in "You may rest 2 cards:"
/// or "If you have 2 or less cards,", and what happens then.
List<({String text, bool isCondition})> effectParts(String text) => [
  for (final sentence in _sentence.allMatches(text).map((match) => match[0]!))
    if (_condition.stringMatch(sentence) case final condition?) ...[
      (text: condition, isCondition: true),
      (text: sentence.substring(condition.length), isCondition: false),
    ] else
      (text: sentence, isCondition: false),
];

/// The kinds of words in brackets. They have the same colors in light and dark,
/// like the pictures of the cards around them.
enum EffectSign {
  timing(Color(0xFF1B6A9E)),
  limit(Color(0xFFC2307A)),
  keyword(Color(0xFFB9500B)),
  counter(Color(0xFFC62828)),
  energy(Color(0xFF000000)),
  trigger(Color(0xFFFFD83B), Color(0xFF101010));

  const EffectSign(
    this.background, [
    this.foreground = const Color(0xFFFFFFFF),
  ]);

  final Color background;
  final Color foreground;

  static final _timing = RegExp(
    r'^(?:on |when |activate: |start of |end of |main$)|turn$',
  );

  /// The kind of [label], or null if it is none of them.
  static EffectSign? of(String label, GameWords words) {
    final word = label.toLowerCase();
    return switch (word) {
      'once per turn' => limit,
      _ when word == words.counter.toLowerCase() => counter,
      _ when word == words.trigger.toLowerCase() => trigger,
      _ when word.startsWith('${words.energy.toLowerCase()} x') => energy,
      _ when _timing.hasMatch(word) => timing,
      _
          when CardKeyword.values.any((keyword) {
            final name = words.keyword(keyword).toLowerCase();
            return word == name || word.startsWith('$name: ');
          }) =>
        keyword,
      _ => null,
    };
  }
}

class const _Sign({
  required final EffectSign sign,
  required final String label,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    return Container(
      margin: EdgeInsets.symmetric(vertical: size * 0.06),
      padding: EdgeInsets.symmetric(horizontal: size * 0.35),
      decoration: BoxDecoration(
        color: sign.background,
        borderRadius: BorderRadius.circular(size * 0.25),
      ),
      child: Text(
        label,
        // The text around it is scaled as a whole.
        textScaler: .noScaling,
        style: style.copyWith(
          color: sign.foreground,
          fontSize: size * 0.9,
          fontWeight: .w700,
        ),
      ),
    );
  }
}
