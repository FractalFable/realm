import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// What a card does, with the look of a printed one: each `[Keyword]` is a small
/// colored sign, what has to be paid is bold, and what only explains a
/// keyword is slanted.
class const EffectText(
  final String text, {
  required final GameWords words,
  required final TextStyle style,
  final int? maxLines,
  final TextAlign? textAlign,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: effectSpans(text, words: words, style: style),
    ),
    style: style,
    maxLines: maxLines,
    overflow: maxLines == null ? null : .ellipsis,
    textAlign: textAlign,
  );
}

/// What a card does as a Life card: white on a black bar with the
/// yellow sign in its corner, as on a printed card.
class const TriggerText(
  final String text, {
  required final GameWords words,
  required final TextStyle style,

  /// Without it, all of the text is shown.
  final int? maxLines,
  super.key,
}) extends StatelessWidget {
  static const _ground = Color(0xFF14100F);

  @override
  Widget build(BuildContext context) {
    final onBar = style.copyWith(color: const Color(0xFFFFFFFF));
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    final sign = '[${words.trigger}]';
    final does = text.trim();
    final rest = does.toLowerCase().startsWith(sign.toLowerCase())
        ? does.substring(sign.length)
        : ' $does';
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.2),
      child: ColoredBox(
        color: _ground,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            size * _Sign.barEdge,
            size * 0.3,
            size * 0.5,
            size * 0.4,
          ),
          child: Text.rich(
            TextSpan(
              children: [
                WidgetSpan(
                  alignment: .middle,
                  child: _Sign(
                    sign: .trigger,
                    label: words.trigger,
                    style: onBar,
                    // A text that is cut off cuts all outside of it, too.
                    isInCorner: maxLines == null,
                  ),
                ),
                ...effectSpans(rest, words: words, style: onBar),
              ],
            ),
            style: onBar,
            maxLines: maxLines,
            overflow: maxLines == null ? null : .ellipsis,
          ),
        ),
      ),
    );
  }
}

/// A keyword of a card outside of its text, with the look that it has there.
class const KeywordSign(
  final String label, {
  required final TextStyle style,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Text.rich(
    WidgetSpan(
      alignment: .middle,
      child: _Sign(sign: .keyword, label: label, style: style),
    ),
    style: style,
  );
}

/// What the trigger of [card] does, with the sign for it in front, or nothing.
String triggerLine(CardDefinition card, GameWords words) {
  final text = card.triggerText.trim();
  final sign = '[${words.trigger}]';
  return text.isEmpty || text.toLowerCase().startsWith(sign.toLowerCase())
      ? text
      : '$sign $text';
}

/// The keywords of [card] that its text does not have as a sign already, in the
/// words of [words].
List<String> keywordsBesideText(CardDefinition card, GameWords words) {
  final signs = {
    for (final match in _brackets.allMatches(card.effectText))
      match[1]!.toLowerCase(),
  };
  // "[Rush: Character]" is a sign of "Rush" and of "Rush: Characters".
  bool isSign(String label) => signs.any(
    (sign) =>
        sign == label || '${sign}s' == label || sign.startsWith('$label: '),
  );
  return [
    for (final keyword in card.keywords)
      if (words.keyword(keyword) case final label
          when !isSign(label.toLowerCase()))
        label,
  ];
}

final _brackets = RegExp(r'\[([^\]]+)\]');

// "(This card can attack at once.)", but not the number or the name of a card.
final _reminder = RegExp(r'\([A-Z][^() ]*(?: [^() ]+){3,}\)');

// Card files have a list of effects in one line, and printed cards one for each.
final _nextItem = RegExp(r'(?<=\S) +• *');

/// The parts of an [EffectText], for a text that has others, too. [style] is the
/// one of the text around them.
List<InlineSpan> effectSpans(
  String effect, {
  required GameWords words,
  required TextStyle style,
}) {
  final text = effect.replaceAll(_nextItem, '\n• ');
  final spans = <InlineSpan>[];
  final reminders = _reminder.allMatches(text).toList();
  void plain(int from, int to, {required bool isBold}) {
    var at = from;
    void add(int end, {required bool isReminder}) {
      if (end <= at) return;
      spans.add(
        TextSpan(
          text: text.substring(at, end),
          style: isReminder
              ? const TextStyle(fontStyle: .italic)
              : isBold
              ? const TextStyle(fontWeight: .w800)
              : null,
        ),
      );
      at = end;
    }

    for (final reminder in reminders) {
      if (reminder.end <= at || reminder.start >= to) continue;
      add(reminder.start, isReminder: false);
      add(math.min(reminder.end, to), isReminder: true);
    }
    add(to, isReminder: false);
  }

  var start = 0;
  for (final (text: part, :isCost) in effectParts(text)) {
    var from = start;
    for (final match in _brackets.allMatches(part)) {
      final label = match[1]!;
      final sign = EffectSign.of(label, words);
      // The names of cards are in brackets, too.
      if (sign == null) continue;
      plain(from, start + match.start, isBold: isCost);
      spans.add(
        WidgetSpan(
          alignment: .middle,
          child: _Sign(sign: sign, label: label, style: style),
        ),
      );
      from = start + match.end;
    }
    start += part.length;
    plain(from, start, isBold: isCost);
  }
  return spans;
}

// What is in brackets belongs together, and the full stops in "K.O." do not end
// a sentence.
final _sentence = RegExp(r'(?:\[[^\]]*\]|[A-Z]\.|\.(?!\s|$)|[^.\n])+\.?|[.\n]');

// First the signs that say when, and then what has to be paid.
final _cost = RegExp(
  r'^(?!(?:\s*\[[^\]]*\])*\s*Choose )((?:\s*\[[^\]]*\])*\s*)'
  r'((?:\[[^\]]*\]|[^:\[])+:)(?=\s)',
);

/// [text] in parts: what has to be paid, as in "You may rest 2 cards:", and what
/// happens then.
List<({String text, bool isCost})> effectParts(String text) => [
  for (final sentence in _sentence.allMatches(text).map((match) => match[0]!))
    if (_cost.firstMatch(sentence) case final match?) ...[
      if (match[1]!.isNotEmpty) (text: match[1]!, isCost: false),
      (text: match[2]!, isCost: true),
      (text: sentence.substring(match.end), isCost: false),
    ] else
      (text: sentence, isCost: false),
];

/// The kinds of words in brackets, in the colors of printed cards. They are the
/// same in light and dark, like the pictures of the cards around them.
enum EffectSign {
  timing(Color(0xFF0B7FB8)),
  limit(Color(0xFFD94A84)),
  keyword(Color(0xFFE2703A)),
  counter(Color(0xFFD40808)),
  energy(Color(0xFF000000)),
  trigger(Color(0xFFFFE03C), Color(0xFF101010));

  const EffectSign(
    this.background, [
    this.foreground = const Color(0xFFFFFFFF),
  ]);

  final Color background;
  final Color foreground;

  static final _timing = RegExp(
    "^(?:on (?:play|ko|k[.]o[.]|block|(?:your )?opponent's attack)"
    '|when attack(?:ing|ed)|activate:? main|main'
    "|(?:start|end) of (?:game|(?:(?:your|(?:your )?opponent's) )?turn)"
    "|(?:your|(?:your )?opponent's) turn)"
    r'$',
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

  /// Whether it fills the corner of the bar of a [TriggerText].
  final bool isInCorner = false,
}) extends StatelessWidget {
  /// How far the bar goes on to the left of the text, for each pixel of it.
  static const barEdge = 0.5;

  @override
  Widget build(BuildContext context) {
    final size = style.fontSize!;
    final isPointed = sign == .keyword;
    final text = Text(
      label,
      // The text around it is scaled as a whole.
      textScaler: .noScaling,
      style: style.copyWith(
        color: sign.foreground,
        // White on orange can be read in bold from 14 on, which small text is.
        fontSize: size * 0.97,
        fontWeight: .w700,
        height: switch (style.height) {
          final height? => height * 0.9,
          null => null,
        },
      ),
    );
    return Padding(
      // Between the signs of two lines.
      padding: EdgeInsets.symmetric(vertical: size * 0.01),
      child: CustomPaint(
        painter: _SignPainter(sign, size: size, isInCorner: isInCorner),
        child: Padding(
          padding: EdgeInsets.only(
            top: size * 0.06,
            bottom: size * 0.06,
            left: size * (isInCorner ? 0 : (isPointed ? 0.6 : 0.4)),
            right: size * (isPointed ? 0.6 : (sign == .trigger ? 0.9 : 0.4)),
          ),
          child: sign == .counter
              ? Row(
                  mainAxisSize: .min,
                  children: [
                    Icon(
                      RealmIcons.lightning,
                      size: size * 0.8,
                      color: EffectSign.trigger.background,
                    ),
                    Flexible(child: text),
                  ],
                )
              : text,
        ),
      ),
    );
  }
}

/// Each kind has a shape of its own, so that nobody needs the colors.
class const _SignPainter(
  final EffectSign sign, {
  required final double size,
  required final bool isInCorner,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size box) {
    final fill = Paint()..color = sign.background;
    if (isInCorner) {
      // Over the edge of the text, up to where the bar ends.
      final bottom = box.height;
      canvas.drawPath(
        Path()
          ..moveTo(-size, -size)
          ..lineTo(box.width + size * 0.2, -size)
          ..lineTo(box.width - size * 0.6, bottom)
          ..lineTo(-size, bottom)
          ..close(),
        fill,
      );
      return;
    }
    final line = size * 0.07;
    final rect = (Offset.zero & box).deflate(line / 2);
    final path = switch (sign) {
      .timing || .counter || .energy =>
        Path()
          ..addRRect(.fromRectAndRadius(rect, Radius.circular(size * 0.25))),
      .limit =>
        Path()..addRRect(
          .fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
        ),
      .keyword =>
        Path()
          ..moveTo(rect.left, rect.center.dy)
          ..lineTo(rect.left + size * 0.4, rect.top)
          ..lineTo(rect.right - size * 0.4, rect.top)
          ..lineTo(rect.right, rect.center.dy)
          ..lineTo(rect.right - size * 0.4, rect.bottom)
          ..lineTo(rect.left + size * 0.4, rect.bottom)
          ..close(),
      .trigger =>
        Path()
          ..moveTo(rect.left, rect.top)
          ..lineTo(rect.right, rect.top)
          ..lineTo(rect.right - size * 0.65, rect.bottom)
          ..lineTo(rect.left, rect.bottom)
          ..close(),
    };
    canvas
      ..drawPath(path, fill)
      // A black sign has to be seen on a dark page, too.
      ..drawPath(
        path,
        Paint()
          ..style = .stroke
          ..strokeWidth = line
          ..strokeJoin = .round
          ..color = const Color(0xFFFFFFFF),
      );
  }

  @override
  bool shouldRepaint(_SignPainter old) =>
      sign != old.sign || size != old.size || isInCorner != old.isInCorner;
}
