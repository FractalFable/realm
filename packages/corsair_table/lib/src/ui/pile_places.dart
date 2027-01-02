import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'ability_labels.dart';

/// What the place [index] is called in a pile of [size] cards, both from the
/// top. [fromBottom] counts from there, for cards that are put below the others.
String pilePlace(int index, {required int size, bool fromBottom = false}) {
  if (index == 0) return 'Top';
  if (index == size - 1) return 'Bottom';
  return fromBottom ? '${_nth(size - index)} from bottom' : _nth(index + 1);
}

/// Whether [place] is an end of a pile, and not somewhere between.
bool isPileEnd(String place) =>
    place.startsWith('Top') || place.startsWith('Bottom');

String _nth(int number) =>
    '$number${switch ((number % 100, number % 10)) {
      (11 || 12 || 13, _) => 'th',
      (_, 1) => 'st',
      (_, 2) => 'nd',
      (_, 3) => 'rd',
      _ => 'th',
    }}';

/// Where [effect] puts the cards that a player chooses for it, one after the
/// other, or `null` if they go to no pile in which the order counts.
///
/// Not for a [PayOrMoreEffect]: the match asks for the order afterwards. It does
/// that for [CardDestination.deckTopOrBottom], too.
CardDestination? _pileOf(EffectStep effect) => switch (effect) {
  BottomDeckEffect() => .deckBottom,
  MoveCardsEffect(:final to) => switch (to) {
    .deckTop ||
    .deckBottom ||
    .deckTopOrBottom ||
    .lifeTop ||
    .lifeBottom ||
    .lifeTopOrBottom => to,
    .hand || .trash || .deckShuffled => null,
  },
  _ => null,
};

/// Whether the order in which the player taps the cards for [prompt] says where
/// each of them lies afterwards.
bool isOrderedBy(SelectTargetsPrompt prompt) =>
    mostTargets(prompt) > 1 && _pileOf(prompt.pendingEffect) != null;

/// What the order does of cards that are put on top of others.
const firstOnTop = 'The first one goes on top';

/// What the order of the chosen cards does, or `null` if it does nothing.
String? orderNote(SelectTargetsPrompt prompt) => !isOrderedBy(prompt)
    ? null
    : switch (_pileOf(prompt.pendingEffect)) {
        .deckTop || .lifeTop => firstOnTop,
        .deckBottom || .lifeBottom => 'The last one goes to the bottom',
        // All go to one end.
        .deckTopOrBottom =>
          'Next, you choose the top or the bottom, and the order',
        // The match asks about one after the other.
        _ => 'You place number 1 first, and number 2 above or below it',
      };

/// Where the card [id] will lie once the player confirms the [chosen] ones, or
/// `null` if that is not settled by their order.
String? chosenPlace(
  ProjectedGameState state,
  PendingPrompt? prompt,
  List<String> chosen,
  String id,
) {
  if (prompt is! SelectTargetsPrompt ||
      !isOrderedBy(prompt) ||
      !chosen.contains(id)) {
    return null;
  }
  final to = _pileOf(prompt.pendingEffect)!;
  if (to.ends != null) return null;
  // Each card goes to the pile of its owner.
  final owner = _ownerOf(state, id) ?? prompt.player;
  final together = [
    for (final other in chosen)
      if ((_ownerOf(state, other) ?? prompt.player) == owner) other,
  ];
  final board = state.boardOf(owner);
  final others = to.isLife ? board.lifeCount : board.deckCount;
  final isBelow = to == .deckBottom || to == .lifeBottom;
  return pilePlace(
    together.indexOf(id) + (isBelow ? others : 0),
    size: together.length + others,
    fromBottom: isBelow,
  );
}

/// Whose card [id] is, or `null` if the viewer does not see it.
PlayerSeat? _ownerOf(ProjectedGameState state, String id) =>
    state.findInPlay(id)?.$1 ??
    PlayerSeat.values
        .where(
          (seat) => [
            ...?state.boardOf(seat).visibleHand,
            ...state.boardOf(seat).trash,
          ].any((card) => card.instanceId == id),
        )
        .firstOrNull;

/// The name of a [place] in a pile, above a card or on it. The two ends stand
/// out, because they are what a player looks for.
class const PilePlaceLabel(final String place, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isEnd = isPileEnd(place);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isEnd ? InkColors.yellow : InkColors.ink,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: isEnd ? InkColors.ink : InkColors.white),
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 8, vertical: 1),
        child: Text(
          place,
          maxLines: 1,
          style: context.texts.label.copyWith(
            color: isEnd ? InkColors.ink : InkColors.white,
            fontWeight: .w700,
          ),
        ),
      ),
    );
  }
}

/// The name of a [place] in a pile, large on a chosen card.
class const PilePlaceOnCard(
  final String place, {
  required final double cardWidth,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, 0.1),
    child: SizedBox(
      width: cardWidth * 0.86,
      height: cardWidth * 0.26,
      child: FittedBox(child: PilePlaceLabel(place)),
    ),
  );
}
