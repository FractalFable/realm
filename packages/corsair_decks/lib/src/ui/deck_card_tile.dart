import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_card_details.dart';
import 'deck_card_face.dart';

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

/// The whole picture of a card, and below it the buttons that change how many
/// copies are in the deck.
///
/// A click on the picture adds one copy, and one with the right button adds
/// four. A long press shows everything about the card, and so does a button that
/// is there while the mouse or the keyboard is on the picture.
class DeckCardTile extends StatefulWidget {
  /// Creates a card tile for [card].
  const DeckCardTile({
    required this.card,
    required this.count,
    required this.maxCopies,
    required this.onAdd,
    required this.onAddPlayset,
    required this.onRemove,
    super.key,
    this.art,
    this.isSmall = false,
    this.marksChosen = true,
    this.words = const GameWords(),
    this.keyPrefix = 'corsair_decks_pool',
  });

  /// Card metadata from the active catalog.
  final CardDefinition card;

  /// Copies of this exact printing currently in the deck.
  final int count;

  /// Maximum legal copies allowed for [CardDefinition.baseCardId].
  final int maxCopies;

  /// Callback invoked when the user taps the `+` button or the picture.
  final VoidCallback onAdd;

  /// Adds four copies, or as many as are still allowed.
  final VoidCallback onAddPlayset;

  /// Callback invoked when the user taps the `-` button.
  final VoidCallback onRemove;

  /// Draws the picture of the card. Without it, the card is drawn as text.
  final DeckArtBuilder? art;

  /// Whether the count is on the picture instead of between the buttons, so
  /// that the tile can be narrower.
  final bool isSmall;

  /// Whether a card that is in the deck has a frame, and says how many copies
  /// it can have. In the deck itself, that would be every card.
  final bool marksChosen;

  /// What the game calls its parts.
  final GameWords words;

  /// Prefix for child widget [ValueKey]s so pool tiles and deck rows stay
  /// uniquely addressable.
  final String keyPrefix;

  /// The room between the picture and the buttons, and that of the buttons.
  static const double controlsHeight = 48;

  @override
  State<DeckCardTile> createState() => _DeckCardTileState();
}

class _DeckCardTileState extends State<DeckCardTile> {
  bool _isPointedAt = false;
  bool _hasFocus = false;

  @override
  Widget build(BuildContext context) {
    final DeckCardTile(
      :card,
      :count,
      :maxCopies,
      :onAdd,
      :onAddPlayset,
      :onRemove,
      :art,
      :isSmall,
      :marksChosen,
      :words,
      :keyPrefix,
    ) = widget;
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final status = deckCardCopyStatus(count: count, maxCopies: maxCopies);
    final isWrong = status == .overLimit || (status == .banned && count > 0);
    final countColor = switch (status) {
      _ when isWrong => colors.danger,
      .maxed => colors.leaf,
      _ when count > 0 => colors.brand,
      _ => colors.inkSoft,
    };
    final warning = switch (status) {
      .banned => 'Banned',
      .overLimit => 'Over limit',
      _ => null,
    };
    final frame = switch (isWrong) {
      true => (colors.danger, 3.0),
      false when count > 0 && marksChosen => (colors.brand, 3.0),
      false => (colors.line, 1.0),
    };

    final face = DeckCardFace(
      card: card,
      art: art,
      words: words,
      isSmall: isSmall,
      keyPrefix: keyPrefix,
    );
    final pressable = Semantics(
      identifier: '${keyPrefix}_card_${card.id}',
      label: [
        deckCardSummary(card, words),
        '$count of $maxCopies in the deck',
        ?warning,
      ].join(', '),
      hint: 'Adds one to the deck. A long press shows all of the card',
      button: true,
      excludeSemantics: true,
      onTap: onAdd,
      onLongPress: _showDetails,
      child: RealmPressable(
        key: ValueKey('${keyPrefix}_card_${card.id}'),
        corners: deckCardCorners,
        onPressed: onAdd,
        onSecondaryPressed: onAddPlayset,
        onLongPress: _showDetails,
        child: DecoratedBox(
          key: ValueKey('${keyPrefix}_frame_${card.id}'),
          position: .foreground,
          decoration: BoxDecoration(
            borderRadius: deckCardCorners,
            border: Border.all(color: frame.$1, width: frame.$2),
          ),
          child: Stack(
            fit: .expand,
            children: [
              if (status == .banned)
                Opacity(opacity: 0.45, child: face)
              else
                face,
              if (warning != null)
                Align(
                  child: RealmTag(
                    key: ValueKey('${keyPrefix}_status_${card.id}'),
                    tone: .bad,
                    child: Text(warning),
                  ),
                ),
              if (isSmall && count > 0)
                Align(
                  // Where it hides neither the cost and power nor the name.
                  alignment: const Alignment(1, 0.35),
                  child: _CountBadge(
                    key: ValueKey('${keyPrefix}_count_${card.id}'),
                    label: marksChosen ? '$count/$maxCopies' : '$count×',
                    isWrong: isWrong,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final picture = MouseRegion(
      onEnter: (_) => setState(() => _isPointedAt = true),
      onExit: (_) => setState(() => _isPointedAt = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (value) => setState(() => _hasFocus = value),
        child: Stack(
          fit: .expand,
          children: [
            pressable,
            if (_isPointedAt || _hasFocus)
              Align(
                // Below the power, where a card has only its picture.
                alignment: const Alignment(1, -0.7),
                child: _DetailsButton(
                  key: ValueKey('${keyPrefix}_details_${card.id}'),
                  identifier: '${keyPrefix}_details_${card.id}',
                  label: 'Show all of ${card.nameWithId}',
                  onPressed: _showDetails,
                ),
              ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      children: [
        AspectRatio(aspectRatio: deckCardShape, child: picture),
        SizedBox(
          height: DeckCardTile.controlsHeight,
          child: Row(
            mainAxisAlignment: .spaceBetween,
            children: [
              if (count == 0)
                const SizedBox(width: 48)
              else
                Semantics(
                  identifier: '${keyPrefix}_remove_${card.id}',
                  child: RealmIconButton(
                    key: ValueKey('${keyPrefix}_remove_${card.id}'),
                    tooltip: 'Remove one ${card.nameWithId}',
                    onPressed: onRemove,
                    icon: const Icon(RealmIcons.minusCircle),
                  ),
                ),
              if (!isSmall)
                Expanded(
                  child: Text(
                    '$count/$maxCopies',
                    key: ValueKey('${keyPrefix}_count_${card.id}'),
                    textAlign: .center,
                    maxLines: 1,
                    style: texts.label.copyWith(color: countColor),
                  ),
                ),
              Semantics(
                identifier: '${keyPrefix}_add_${card.id}',
                child: RealmIconButton(
                  key: ValueKey('${keyPrefix}_add_${card.id}'),
                  tooltip: 'Add one ${card.nameWithId}',
                  onPressed: onAdd,
                  icon: const Icon(RealmIcons.plusCircle),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showDetails() => showDeckCardDetails(
    context,
    words: widget.words,
    card: widget.card,
    traits: normalizedCardTraits(widget.card),
    art: widget.art,
  ).ignore();
}

/// Opens everything about a card, from on top of its picture.
class _DetailsButton extends StatelessWidget {
  const _DetailsButton({
    required this.identifier,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String identifier;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      identifier: identifier,
      child: RealmPressable.builder(
        onPressed: onPressed,
        builder: (context, states) => SizedBox.square(
          dimension: 48,
          child: Center(
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: CircleBorder(
                  side: BorderSide(
                    color: states.isEmpty ? colors.onNight : colors.brand,
                    width: 2,
                  ),
                ),
                color: colors.night,
              ),
              child: Padding(
                padding: const .all(6),
                child: Icon(
                  RealmIcons.eye,
                  size: 20,
                  color: colors.onNight,
                  semanticLabel: label,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How many copies of a card are in the deck.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.label, required this.isWrong, super.key});

  final String label;
  final bool isWrong;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Container(
      margin: const .all(5),
      padding: const .symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isWrong ? colors.dangerSoft : colors.night,
        borderRadius: .circular(6),
      ),
      child: Text(
        label,
        style: texts.name.copyWith(
          color: isWrong ? colors.onDangerSoft : colors.onNight,
        ),
      ),
    );
  }
}
