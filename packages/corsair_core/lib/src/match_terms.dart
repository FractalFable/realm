import 'dart:math';

import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'deck.dart';
import 'game_state.dart';

/// Fewest cards in a deck under [MatchTerms.freeDecks], unless the rules of the
/// game allow even smaller ones.
const int minFreeDeckSize = 20;

/// Head start of one seat.
@immutable
class const SeatTerms({
  /// Cards that this seat holds on top of the usual opening hand.
  final int extraCards = 0,

  /// Active Energy that this seat has before its first turn. It comes out of
  /// the Energy deck, so the total stays the same.
  final int extraEnergy = 0,

  /// Energy cards on top of those that the rules and the Leader allow, so that
  /// this seat can have more Energy late in a match.
  final int moreEnergy = 0,
}) {
  /// Decodes a [SeatTerms] from JSON.
  factory SeatTerms.fromJson(Map<String, Object?> json) => SeatTerms(
    extraCards: (json['extraCards'] as int?) ?? 0,
    extraEnergy: (json['extraEnergy'] as int?) ?? 0,
    moreEnergy: (json['moreEnergy'] as int?) ?? 0,
  );

  /// Encodes these terms to JSON.
  Map<String, Object?> toJson() => {
    if (extraCards != 0) 'extraCards': extraCards,
    if (extraEnergy != 0) 'extraEnergy': extraEnergy,
    if (moreEnergy != 0) 'moreEnergy': moreEnergy,
  };

  @override
  bool operator ==(Object other) =>
      other is SeatTerms &&
      other.extraCards == extraCards &&
      other.extraEnergy == extraEnergy &&
      other.moreEnergy == moreEnergy;

  @override
  int get hashCode => Object.hash(extraCards, extraEnergy, moreEnergy);
}

/// What differs from a normal match, for modes in which a player builds up a
/// deck little by little and opponents may be stronger than they should be.
/// Online, only [choosers] differ.
@immutable
class const MatchTerms({
  /// Whether decks may have any size from [minFreeDeckSize], and any copies and
  /// colors.
  final bool freeDecks = false,
  final SeatTerms p1 = const SeatTerms(),
  final SeatTerms p2 = const SeatTerms(),

  /// The players who choose the target of an effect or a cost themselves, even
  /// if they have no other choice. For the others the engine takes it, which
  /// is what bots know. Nobody is asked from which card Energy comes if only
  /// one has any.
  ///
  /// They stay for the whole match, or it could not be played again. So who
  /// plays on from a replay chooses only where its players did.
  final Set<PlayerSeat> choosers = const {},

  /// Whether [choosers] are also asked for the spot of each Character that an
  /// effect plays. Matches from before that question have no answers to it, so
  /// they go on without.
  final bool choosersPlace = false,

  /// Whether that question comes as soon as the Character is played, and not
  /// after the rest of the effect. Matches from before have their answers in the
  /// other order.
  final bool placesAtOnce = false,

  /// Whether [choosers] are also asked for the order of the cards that are left
  /// after a search and go to the bottom of the deck. Without it, they keep the
  /// order that they had.
  final bool choosersOrder = false,

  /// Whether cards that go to the top or the bottom of a pile "in any order" can
  /// be split between both. They cannot: all go to the same end. Only matches
  /// from before that rule have `true`, or they could not be played again.
  final bool splitsEnds = false,

  /// Whether a `PlayFromTrashEffect` does nothing if the board is full. It does
  /// not: the player chooses who makes room. Only matches from before that have
  /// `true`, because they have no answers to that question.
  final bool skipsWhenFull = false,
}) {
  /// Decodes a [MatchTerms] from JSON.
  factory MatchTerms.fromJson(Map<String, Object?> json) => MatchTerms(
    freeDecks: (json['freeDecks'] as bool?) ?? false,
    p1: SeatTerms.fromJson((json['p1'] as Map<String, Object?>?) ?? const {}),
    p2: SeatTerms.fromJson((json['p2'] as Map<String, Object?>?) ?? const {}),
    choosers: {
      for (final seat in json['choosers'] as List<Object?>? ?? const [])
        PlayerSeat.fromName(seat! as String),
    },
    choosersPlace: (json['choosersPlace'] as bool?) ?? false,
    placesAtOnce: (json['placesAtOnce'] as bool?) ?? false,
    choosersOrder: (json['choosersOrder'] as bool?) ?? false,
    splitsEnds: json['oneEnd'] != true,
    skipsWhenFull: json['makesRoom'] != true,
  );

  /// These terms with other [choosers], who are asked for spots if [place], and
  /// for the order after a search if [order].
  MatchTerms withChoosers(
    Set<PlayerSeat> choosers, {
    bool place = false,
    bool order = false,
  }) => MatchTerms(
    freeDecks: freeDecks,
    p1: p1,
    p2: p2,
    choosers: choosers,
    choosersPlace: place,
    placesAtOnce: place,
    choosersOrder: order,
  );

  /// Whether the decks and the start are those of a normal match.
  bool get isFair => withChoosers(const {}) == standard;

  /// A normal match.
  static const standard = MatchTerms();

  /// Encodes these terms to JSON.
  Map<String, Object?> toJson() => {
    if (freeDecks) 'freeDecks': true,
    if (p1 != const SeatTerms()) 'p1': p1.toJson(),
    if (p2 != const SeatTerms()) 'p2': p2.toJson(),
    if (choosers.isNotEmpty)
      'choosers': [
        for (final seat in PlayerSeat.values)
          if (choosers.contains(seat)) seat.name,
      ],
    if (choosersPlace) 'choosersPlace': true,
    if (placesAtOnce) 'placesAtOnce': true,
    if (choosersOrder) 'choosersOrder': true,
    // Older matches do not say anything.
    if (!splitsEnds) 'oneEnd': true,
    if (!skipsWhenFull) 'makesRoom': true,
  };

  @override
  bool operator ==(Object other) =>
      other is MatchTerms &&
      other.freeDecks == freeDecks &&
      other.p1 == p1 &&
      other.p2 == p2 &&
      other.choosers.length == choosers.length &&
      other.choosers.containsAll(choosers) &&
      other.choosersPlace == choosersPlace &&
      other.placesAtOnce == placesAtOnce &&
      other.choosersOrder == choosersOrder &&
      other.splitsEnds == splitsEnds &&
      other.skipsWhenFull == skipsWhenFull;

  @override
  int get hashCode => Object.hash(
    freeDecks,
    p1,
    p2,
    Object.hashAllUnordered(choosers),
    choosersPlace,
    placesAtOnce,
    choosersOrder,
    splitsEnds,
    skipsWhenFull,
  );
}

const _onlyForFullDecks = {
  DeckIssueCode.wrongMainDeckSize,
  DeckIssueCode.colorMismatch,
  DeckIssueCode.notAllowedByLeader,
  DeckIssueCode.copyLimitExceeded,
  DeckIssueCode.bannedCard,
};

/// What keeps [deck] from being played under [MatchTerms.freeDecks].
List<DeckValidationIssue> validateFreeDeck(DeckList deck, CardCatalog catalog) {
  final size = deck.mainDeckCount;
  final minSize = min(minFreeDeckSize, catalog.rules.minDeckSize);
  final dealt = catalog.rules.dealt(catalog[deck.leaderId]?.life ?? 0);
  return [
    for (final issue in validateDeck(deck, catalog))
      if (!_onlyForFullDecks.contains(issue.code)) issue,
    if (size < minSize)
      DeckValidationIssue(
        code: .wrongMainDeckSize,
        message: 'Main deck has $size cards (must be at least $minSize).',
      )
    else if (size <= dealt)
      DeckValidationIssue(
        code: .wrongMainDeckSize,
        message:
            'Main deck has $size cards, but a player gets $dealt before the '
            'first turn.',
      ),
  ];
}
