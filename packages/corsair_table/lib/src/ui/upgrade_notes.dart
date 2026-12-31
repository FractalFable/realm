import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// What the upgrades of [card] do, apart from its own text: each below the gold
/// label that is on its picture, too.
class const UpgradeNotes({
  required final CardDefinition card,
  required final GameWords words,
  required final TextStyle style,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      spacing: 10,
      children: [
        for (final (:name, :text) in card.upgradeNotes)
          Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            spacing: 4,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.emberSoft,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: colors.ember),
                ),
                child: Padding(
                  padding: const .symmetric(horizontal: 7, vertical: 2),
                  child: Row(
                    mainAxisSize: .min,
                    spacing: 5,
                    children: [
                      Icon(
                        RealmIcons.sparkle,
                        size: style.fontSize,
                        color: colors.onEmberSoft,
                      ),
                      Flexible(
                        child: Text(
                          name,
                          style: style.copyWith(
                            color: colors.onEmberSoft,
                            fontWeight: .w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              EffectText(text, words: words, style: style),
            ],
          ),
      ],
    );
  }
}

/// All that [card] does as one text, for places with little room. The names of
/// its upgrades are on gold.
class const BriefCardText({
  required final CardDefinition card,
  required final GameWords words,
  required final TextStyle style,

  /// Between the parts.
  final String separator = '\n',

  /// In front of what the card does, and after it.
  final String? before,
  final String? after,
  final int? maxLines,
  final TextAlign? textAlign,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final onGold = TextStyle(
      color: context.colors.onEmberSoft,
      backgroundColor: context.colors.emberSoft,
      fontWeight: .w700,
    );
    List<InlineSpan> signed(String text) =>
        effectSpans(text, words: words, style: style);
    final parts = [
      if (before case final before?) TextSpan(text: before),
      if (card.ownText.isNotEmpty) TextSpan(children: signed(card.ownText)),
      for (final (:name, :text) in card.upgradeNotes)
        TextSpan(
          children: [
            // Spaces that no line begins or ends with.
            TextSpan(text: '\u00A0$name:\u00A0', style: onGold),
            ...signed(' $text'),
          ],
        ),
      if (after case final after?) TextSpan(children: signed(after)),
    ];
    return Text.rich(
      TextSpan(
        children: [
          for (final (index, part) in parts.indexed) ...[
            if (index > 0) TextSpan(text: separator),
            part,
          ],
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : .ellipsis,
      textAlign: textAlign,
    );
  }
}
