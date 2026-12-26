import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_color_visuals.dart';

const _maxVisibleTraits = 3;
const _maxCopyPips = 6;

/// Copy-limit status of a card printing relative to the active deck and format.
enum DeckCardCopyStatus {
  /// Legal copies can be added and none are currently in the deck.
  available,

  /// Some copies are in the deck, below the maximum allowed limit.
  partial,

  /// The deck has reached the exact maximum allowed copy count.
  maxed,

  /// The deck exceeds the maximum allowed copy count.
  overLimit,

  /// The card is banned in the active format (`maxCopies <= 0`).
  banned,
}

/// Computes the [DeckCardCopyStatus] for [count] copies against [maxCopies].
DeckCardCopyStatus deckCardCopyStatus({
  required int count,
  required int maxCopies,
}) {
  if (maxCopies <= 0) return .banned;
  if (count > maxCopies) return .overLimit;
  if (count == maxCopies) return .maxed;
  if (count > 0) return .partial;
  return .available;
}

/// Returns `true` when [card] carries Life Trigger text or a `lifeTrigger`
/// ability.
bool cardHasLifeTrigger(CardDefinition card) =>
    card.triggerText.trim().isNotEmpty ||
    card.abilities.any((ability) => ability.trigger == .lifeTrigger);

/// Returns trimmed, non-empty traits from [card], deduplicated
/// case-insensitively while preserving first-seen casing and order.
List<String> normalizedCardTraits(CardDefinition card) {
  final seen = <String>{};
  final normalized = <String>[];
  for (final raw in card.traits) {
    final trait = raw.trim();
    if (trait.isEmpty) continue;
    if (seen.add(trait.toLowerCase())) {
      normalized.add(trait);
    }
  }
  return List.unmodifiable(normalized);
}

/// Self-contained card tile rendered directly from [CardDefinition] with
/// quantity controls for adding or removing copies from the active deck.
class DeckCardTile extends StatelessWidget {
  /// Creates a card tile for [card].
  const DeckCardTile({
    required this.card,
    required this.count,
    required this.maxCopies,
    required this.onAdd,
    required this.onRemove,
    super.key,
    this.keyPrefix = 'corsair_decks_pool',
  });

  /// Card metadata from the active catalog.
  final CardDefinition card;

  /// Copies of this exact printing currently in the deck.
  final int count;

  /// Maximum legal copies allowed for [CardDefinition.baseCardId].
  final int maxCopies;

  /// Callback invoked when the user taps the `+` button.
  final VoidCallback onAdd;

  /// Callback invoked when the user taps the `-` button.
  final VoidCallback onRemove;

  /// Prefix for child widget [ValueKey]s so pool tiles and deck rows stay
  /// uniquely addressable.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final status = deckCardCopyStatus(count: count, maxCopies: maxCopies);
    final orderedColors = [
      for (final color in CardColor.values)
        if (card.colors.contains(color)) color,
    ];
    final orderedKeywords = [
      for (final keyword in CardKeyword.values)
        if (card.keywords.contains(keyword)) keyword,
    ];
    final traits = normalizedCardTraits(card);
    final visibleTraits = traits
        .take(_maxVisibleTraits)
        .toList(growable: false);
    final traitOverflow = traits.length - visibleTraits.length;
    final hasTrigger = cardHasLifeTrigger(card);
    final effectText = card.effectText.trim();
    final rawTriggerText = card.triggerText.trim();
    final triggerLine = rawTriggerText.isEmpty
        ? ''
        : (rawTriggerText.toLowerCase().startsWith('[trigger]')
              ? rawTriggerText
              : '[Trigger] $rawTriggerText');

    final backgroundColor = switch (status) {
      .banned when count <= 0 => colors.sunken,
      _ when count > 0 => colors.raised,
      _ => colors.surface,
    };
    final borderColor = switch (status) {
      .banned || .overLimit => colors.danger,
      _ when count > 0 => colors.brand,
      _ => colors.line,
    };
    final countColor = switch (status) {
      .overLimit => colors.danger,
      .banned when count > 0 => colors.danger,
      .maxed => colors.leaf,
      _ when count > 0 => colors.brand,
      _ => colors.inkSoft,
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            ExcludeSemantics(
              child: _ColorAccentStripe(
                key: ValueKey('${keyPrefix}_accent_${card.id}'),
                colors: orderedColors,
                brightness: brightness,
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: MergeSemantics(
                        child: Column(
                          crossAxisAlignment: .start,
                          mainAxisSize: .min,
                          spacing: 5,
                          children: [
                            Row(
                              spacing: 6,
                              children: [
                                for (final color in orderedColors)
                                  CardColorDot(color: color),
                                Expanded(
                                  child: Text(
                                    card.name,
                                    style: texts.name,
                                    maxLines: 1,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              '${card.id} • ${cardTypeLabel(card.type)}',
                              style: texts.tiny.copyWith(color: colors.inkSoft),
                              maxLines: 1,
                              overflow: .ellipsis,
                            ),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                if (status == .banned)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_status_${card.id}',
                                    ),
                                    tone: .bad,
                                    child: const Text('Banned'),
                                  )
                                else if (status == .overLimit)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_status_${card.id}',
                                    ),
                                    tone: .bad,
                                    child: const Text('Over limit'),
                                  )
                                else if (status == .maxed)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_status_${card.id}',
                                    ),
                                    tone: .good,
                                    child: const Text('Maxed'),
                                  ),
                                if (card.cost case final cost?)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_cost_${card.id}',
                                    ),
                                    child: Text('Cost $cost'),
                                  ),
                                if (card.power case final power?)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_power_${card.id}',
                                    ),
                                    child: Text('Power $power'),
                                  ),
                                if (card.counter > 0)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_counter_${card.id}',
                                    ),
                                    tone: .good,
                                    child: Text('Counter +${card.counter}'),
                                  ),
                                if (hasTrigger)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_trigger_badge_${card.id}',
                                    ),
                                    tone: .attention,
                                    child: const Text('Trigger'),
                                  ),
                                for (final keyword in orderedKeywords)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_keyword_${card.id}_'
                                      '${keyword.name}',
                                    ),
                                    tone: .brand,
                                    child: Text(cardKeywordLabel(keyword)),
                                  ),
                                for (final trait in visibleTraits)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_trait_${card.id}_$trait',
                                    ),
                                    child: Text(trait),
                                  ),
                                if (traitOverflow > 0)
                                  RealmTag(
                                    key: ValueKey(
                                      '${keyPrefix}_traits_more_${card.id}',
                                    ),
                                    child: Text('+$traitOverflow more'),
                                  ),
                              ],
                            ),
                            if (effectText.isNotEmpty)
                              Text(
                                effectText,
                                style: texts.small.copyWith(
                                  color: colors.inkSoft,
                                ),
                                maxLines: 2,
                                overflow: .ellipsis,
                              ),
                            if (triggerLine.isNotEmpty)
                              Text(
                                triggerLine,
                                key: ValueKey(
                                  '${keyPrefix}_trigger_text_${card.id}',
                                ),
                                style: texts.tiny.copyWith(color: colors.ember),
                                maxLines: 1,
                                overflow: .ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: .min,
                      mainAxisAlignment: .center,
                      spacing: 4,
                      children: [
                        Row(
                          mainAxisSize: .min,
                          children: [
                            Semantics(
                              identifier: '${keyPrefix}_remove_${card.id}',
                              child: RealmIconButton(
                                key: ValueKey('${keyPrefix}_remove_${card.id}'),
                                tooltip: 'Remove ${card.name}',
                                onPressed: count > 0 ? onRemove : null,
                                icon: const Icon(RealmIcons.minusCircle),
                              ),
                            ),
                            SizedBox(
                              width: 34,
                              child: Text(
                                '$count/$maxCopies',
                                key: ValueKey('${keyPrefix}_count_${card.id}'),
                                textAlign: .center,
                                style: texts.label.copyWith(color: countColor),
                              ),
                            ),
                            Semantics(
                              identifier: '${keyPrefix}_add_${card.id}',
                              child: RealmIconButton(
                                key: ValueKey('${keyPrefix}_add_${card.id}'),
                                tooltip: 'Add ${card.name}',
                                onPressed: onAdd,
                                icon: const Icon(RealmIcons.plusCircle),
                              ),
                            ),
                          ],
                        ),
                        if (maxCopies > 0)
                          ExcludeSemantics(
                            child: _CopyPips(
                              key: ValueKey('${keyPrefix}_pips_${card.id}'),
                              count: count,
                              maxCopies: maxCopies,
                              status: status,
                              colors: colors,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorAccentStripe extends StatelessWidget {
  const _ColorAccentStripe({
    required this.colors,
    required this.brightness,
    super.key,
  });

  final List<CardColor> colors;
  final Brightness brightness;

  static const _radius = BorderRadius.horizontal(left: Radius.circular(11));

  @override
  Widget build(BuildContext context) {
    if (colors.length == 1) {
      return SizedBox(
        width: 6,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: cardColorAccent(colors.first, brightness),
            borderRadius: _radius,
          ),
        ),
      );
    }

    return SizedBox(
      width: 6,
      child: ClipRRect(
        borderRadius: _radius,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            for (final color in colors)
              Expanded(
                child: ColoredBox(color: cardColorAccent(color, brightness)),
              ),
          ],
        ),
      ),
    );
  }
}

class _CopyPips extends StatelessWidget {
  const _CopyPips({
    required this.count,
    required this.maxCopies,
    required this.status,
    required this.colors,
    super.key,
  });

  final int count;
  final int maxCopies;
  final DeckCardCopyStatus status;
  final RealmColors colors;

  @override
  Widget build(BuildContext context) {
    final pipCount = maxCopies.clamp(0, _maxCopyPips);
    final filledColor = switch (status) {
      .overLimit => colors.danger,
      .maxed => colors.leaf,
      _ => colors.brand,
    };

    return Row(
      mainAxisSize: .min,
      spacing: 3,
      children: [
        for (var index = 0; index < pipCount; index++)
          SizedBox(
            width: 14,
            height: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: index < count ? filledColor : colors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
      ],
    );
  }
}
