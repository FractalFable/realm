import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_card_details.dart';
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
    this.width,
    this.words = const GameWords(),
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

  /// The width of the tile, which decides how much it shows. Without one, that
  /// of the screen.
  final double? width;

  /// What the game calls its parts.
  final GameWords words;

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
        : (rawTriggerText.toLowerCase().startsWith(
                '[${words.trigger.toLowerCase()}]',
              )
              ? rawTriggerText
              : '[${words.trigger}] $rawTriggerText');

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

    List<Widget> tags({required bool isFull}) => [
      if (status == .banned)
        _tag('status', 'Banned', tone: .bad)
      else if (status == .overLimit)
        _tag('status', 'Over limit', tone: .bad)
      else if (status == .maxed && isFull)
        _tag('status', 'Maxed', tone: .good),
      if (card.power case final power?) _tag('power', 'Power $power'),
      if (card.counter > 0)
        _tag('counter', '${words.counter} +${card.counter}', tone: .good),
      if (hasTrigger) _tag('trigger_badge', words.trigger, tone: .attention),
      for (final keyword in orderedKeywords)
        _tag(
          'keyword',
          words.keyword(keyword),
          suffix: '_${keyword.name}',
          tone: .brand,
        ),
      if (isFull) ...[
        for (final trait in visibleTraits)
          _tag('trait', trait, suffix: '_$trait'),
        if (traitOverflow > 0) _tag('traits_more', '+$traitOverflow more'),
      ],
    ];
    void showDetails() => showDeckCardDetails(
      words: words,
      context,
      card: card,
      traits: traits,
      triggerLine: triggerLine,
    ).ignore();

    // What the card costs and is called. It opens the rest.
    final title = MergeSemantics(
      child: Semantics(
        identifier: '${keyPrefix}_details_${card.id}',
        hint: 'Shows all of the card',
        child: RealmPressable(
          key: ValueKey('${keyPrefix}_details_${card.id}'),
          corners: Leaf.small,
          onPressed: showDetails,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              spacing: 10,
              children: [
                _CostBadge(
                  key: ValueKey('${keyPrefix}_cost_${card.id}'),
                  cost: card.cost,
                  colors: orderedColors,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      Text(
                        card.name,
                        style: texts.name,
                        maxLines: 2,
                        overflow: .ellipsis,
                      ),
                      Text(
                        '${card.id} • ${words.cardType(card.type)}',
                        style: texts.tiny,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Widget details({required bool isFull}) => GestureDetector(
      behavior: .opaque,
      excludeFromSemantics: true,
      onTap: showDetails,
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: .stretch,
          mainAxisSize: .min,
          spacing: 4,
          children: [
            if (tags(isFull: isFull) case final tags when tags.isNotEmpty)
              Wrap(spacing: 6, runSpacing: 4, children: tags),
            if (effectText.isNotEmpty)
              Text(
                effectText,
                style: texts.small,
                maxLines: 2,
                overflow: .ellipsis,
              ),
            if (triggerLine.isNotEmpty && isFull)
              Text(
                triggerLine,
                key: ValueKey('${keyPrefix}_trigger_text_${card.id}'),
                style: texts.tiny.copyWith(color: colors.ember),
                maxLines: 1,
                overflow: .ellipsis,
              ),
          ],
        ),
      ),
    );
    final copies = Row(
      mainAxisSize: .min,
      children: [
        Semantics(
          identifier: '${keyPrefix}_remove_${card.id}',
          child: RealmIconButton(
            key: ValueKey('${keyPrefix}_remove_${card.id}'),
            tooltip: 'Remove ${card.nameWithId}',
            onPressed: count > 0 ? onRemove : null,
            icon: const Icon(RealmIcons.minusCircle),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 34),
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
            tooltip: 'Add ${card.nameWithId}',
            onPressed: onAdd,
            icon: const Icon(RealmIcons.plusCircle),
          ),
        ),
      ],
    );
    final pips = maxCopies <= 0
        ? null
        : ExcludeSemantics(
            child: _CopyPips(
              key: ValueKey('${keyPrefix}_pips_${card.id}'),
              count: count,
              maxCopies: maxCopies,
              status: status,
              colors: colors,
            ),
          );

    // Not from a LayoutBuilder: in a list, these can break the semantics.
    final tileWidth = width ?? MediaQuery.sizeOf(context).width;
    final textWidth =
        (tileWidth - 24) / MediaQuery.textScalerOf(context).scale(1);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 8, 8),
            child: switch (textWidth) {
              // Beside each other, with everything in sight.
              >= 560 => Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [title, details(isFull: true)],
                    ),
                  ),
                  Column(mainAxisSize: .min, children: [copies, ?pips]),
                ],
              ),
              >= 240 => Column(
                crossAxisAlignment: .stretch,
                spacing: 2,
                children: [
                  Row(
                    spacing: 4,
                    children: [
                      Expanded(child: title),
                      copies,
                    ],
                  ),
                  details(isFull: false),
                ],
              ),
              // Large text on a phone.
              _ => Column(
                crossAxisAlignment: .stretch,
                children: [
                  title,
                  details(isFull: false),
                  Align(alignment: .centerRight, child: copies),
                ],
              ),
            },
          ),
          Positioned(
            top: 0,
            bottom: 0,
            left: 0,
            child: ExcludeSemantics(
              child: _ColorAccentStripe(
                key: ValueKey('${keyPrefix}_accent_${card.id}'),
                colors: orderedColors,
                brightness: brightness,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(
    String name,
    String label, {
    String suffix = '',
    RealmTone tone = .calm,
  }) => RealmTag(
    key: ValueKey('${keyPrefix}_${name}_${card.id}$suffix'),
    tone: tone,
    child: Text(label),
  );
}

/// The number that decides when a card can be played, over its colors.
class _CostBadge extends StatelessWidget {
  const _CostBadge({required this.cost, required this.colors, super.key});

  final int? cost;
  final List<CardColor> colors;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 38, minHeight: 42),
    padding: const .symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      color: context.colors.sunken,
      borderRadius: Leaf.small,
    ),
    child: Column(
      mainAxisSize: .min,
      children: [
        Text(
          cost == null ? '–' : '$cost',
          semanticsLabel: cost == null ? 'No cost' : 'Cost $cost',
          style: context.texts.figure.copyWith(height: 1.15),
        ),
        Row(
          mainAxisSize: .min,
          spacing: 3,
          children: [
            for (final color in colors) CardColorDot(color: color, size: 8),
          ],
        ),
      ],
    ),
  );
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
