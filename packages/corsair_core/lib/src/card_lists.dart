import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'deck.dart';

/// Most copies of one card that a player can own, want, or plan to buy.
const int maxListedCopies = 999;

/// Most different cards on the lists of one player.
const int maxListedCards = 5000;

/// Longest card ID that the lists take.
const int maxListedCardIdLength = 64;

/// Also half of a character, which a database cannot keep as it is.
final _badCharacter = RegExp(
  r'[\x00-\x1F\x7F]|[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
);

/// How many copies of one card a player owns, wants, and plans to buy.
@immutable
class const CardCounts({
  final int owned = 0,
  final int wanted = 0,
  final int toBuy = 0,
}) {
  /// Decodes [CardCounts] from JSON.
  factory CardCounts.fromJson(Map<String, Object?> json) => CardCounts(
    owned: json['owned']! as int,
    wanted: json['wanted']! as int,
    toBuy: json['toBuy']! as int,
  );

  /// Whether the card is on no list and not owned.
  bool get isEmpty => owned == 0 && wanted == 0 && toBuy == 0;

  /// Whether every number is from 0 to [maxListedCopies].
  bool get isValid =>
      [owned, wanted, toBuy].every((n) => n >= 0 && n <= maxListedCopies);

  /// These counts with some of them replaced, each kept in the valid range.
  CardCounts copyWith({int? owned, int? wanted, int? toBuy}) => CardCounts(
    owned: _inRange(owned ?? this.owned),
    wanted: _inRange(wanted ?? this.wanted),
    toBuy: _inRange(toBuy ?? this.toBuy),
  );

  /// These counts after [step].
  CardCounts plus(CardStep step) => copyWith(
    owned: owned + step.owned,
    wanted: wanted + step.wanted,
    toBuy: toBuy + step.toBuy,
  );

  /// Encodes these counts to JSON.
  Map<String, Object?> toJson() => {
    'owned': owned,
    'wanted': wanted,
    'toBuy': toBuy,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CardCounts &&
          other.owned == owned &&
          other.wanted == wanted &&
          other.toBuy == toBuy);

  @override
  int get hashCode => Object.hash(owned, wanted, toBuy);

  @override
  String toString() =>
      'CardCounts(owned: $owned, wanted: $wanted, toBuy: $toBuy)';
}

/// How many copies more, or fewer where a number is negative, a player owns,
/// wants, and plans to buy of [cardId].
///
/// Steps and not new counts are what gets sent and kept, because "one more" is
/// right whatever another device has done meanwhile.
@immutable
class const CardStep(
  final String cardId, {
  final int owned = 0,
  final int wanted = 0,
  final int toBuy = 0,
}) {
  /// The step that leads from [before] to [after].
  CardStep.between(String cardId, CardCounts before, CardCounts after)
    : this(
        cardId,
        owned: after.owned - before.owned,
        wanted: after.wanted - before.wanted,
        toBuy: after.toBuy - before.toBuy,
      );

  /// Decodes a [CardStep] from JSON.
  factory CardStep.fromJson(Map<String, Object?> json) => CardStep(
    json['cardId']! as String,
    owned: json['owned']! as int,
    wanted: json['wanted']! as int,
    toBuy: json['toBuy']! as int,
  );

  /// Whether this changes nothing.
  bool get isEmpty => owned == 0 && wanted == 0 && toBuy == 0;

  /// Whether no number is larger than a list allows.
  bool get isValid =>
      [owned, wanted, toBuy].every((n) => n.abs() <= maxListedCopies);

  /// Encodes this step to JSON.
  Map<String, Object?> toJson() => {
    'cardId': cardId,
    'owned': owned,
    'wanted': wanted,
    'toBuy': toBuy,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CardStep &&
          other.cardId == cardId &&
          other.owned == owned &&
          other.wanted == wanted &&
          other.toBuy == toBuy);

  @override
  int get hashCode => Object.hash(cardId, owned, wanted, toBuy);

  @override
  String toString() =>
      'CardStep($cardId, owned: $owned, wanted: $wanted, toBuy: $toBuy)';
}

int _inRange(int value) => value.clamp(0, maxListedCopies);

/// Why the lists cannot take [cardId], or `null` if they can.
///
/// The card does not have to be in the catalog: players import packs of their
/// own, which the server does not know.
String? checkListedCardId(String cardId) {
  if (cardId.isEmpty || cardId.length > maxListedCardIdLength) {
    return 'A card number must have 1 to $maxListedCardIdLength characters.';
  }
  if (cardId != cardId.trim().toUpperCase() || _badCharacter.hasMatch(cardId)) {
    return 'That is not a card number.';
  }
  return null;
}

/// The cards that a player owns, wants, and plans to buy, by card ID.
@immutable
class CardLists {
  /// Creates [CardLists]. Cards without any count are left out.
  CardLists([Map<String, CardCounts> counts = const {}])
    : counts = Map.unmodifiable({
        for (final MapEntry(:key, :value) in counts.entries)
          if (!value.isEmpty) key: value,
      });

  /// The counts of each card that has any.
  final Map<String, CardCounts> counts;

  /// The counts of [cardId], all zero if it is on no list.
  CardCounts operator [](String cardId) => counts[cardId] ?? const CardCounts();

  /// These lists with the counts in [changed] instead of the earlier ones.
  CardLists withCounts(Map<String, CardCounts> changed) =>
      CardLists({...counts, ...changed});

  /// These lists after all [steps], one after the other.
  CardLists plus(Iterable<CardStep> steps) {
    final changed = {...counts};
    for (final step in steps) {
      changed[step.cardId] = (changed[step.cardId] ?? const CardCounts()).plus(
        step,
      );
    }
    return CardLists(changed);
  }

  /// How many copies of each card the player owns, by its base ID, whatever the
  /// printing.
  Map<String, int> get ownedByBase {
    final owned = <String, int>{};
    for (final MapEntry(:key, :value) in counts.entries) {
      if (value.owned > 0) {
        owned.update(
          normalizeBaseCardId(key),
          (n) => n + value.owned,
          ifAbsent: () => value.owned,
        );
      }
    }
    return owned;
  }

  /// How many copies of a card the player owns, whatever the printing.
  int ownedOfBase(String baseCardId) => _sumOfBase(baseCardId, (c) => c.owned);

  /// How many copies the player already plans to buy, whatever the printing.
  int toBuyOfBase(String baseCardId) => _sumOfBase(baseCardId, (c) => c.toBuy);

  /// How many copies the player already wants, whatever the printing.
  int wantedOfBase(String baseCardId) =>
      _sumOfBase(baseCardId, (c) => c.wanted);

  int _sumOfBase(String baseCardId, int Function(CardCounts) count) {
    var sum = 0;
    for (final MapEntry(:key, :value) in counts.entries) {
      if (normalizeBaseCardId(key) == baseCardId) {
        sum += count(value);
      }
    }
    return sum;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CardLists &&
          other.counts.length == counts.length &&
          other.counts.entries.every((e) => counts[e.key] == e.value));

  @override
  int get hashCode => Object.hashAllUnordered([
    for (final e in counts.entries) Object.hash(e.key, e.value),
  ]);
}

/// A card of a deck of which the player owns too few copies.
@immutable
class const MissingCard({
  required final String cardId,
  required final int needed,
  required final int owned,
}) {
  /// How many more copies the deck needs.
  int get missing => needed - owned;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MissingCard &&
          other.cardId == cardId &&
          other.needed == needed &&
          other.owned == owned);

  @override
  int get hashCode => Object.hash(cardId, needed, owned);

  @override
  String toString() => 'MissingCard($cardId: $owned of $needed)';
}

/// The cards that [deck] needs and the player does not own, the Leader first.
///
/// Any printing of a card will do. If a deck has several printings of the same
/// card, what is missing counts for the first of them.
List<MissingCard> missingFromDeck(DeckList deck, CardLists lists) {
  final needed = <String, ({String cardId, int count})>{};
  void need(String cardId, int count) {
    if (cardId.isEmpty || count <= 0) {
      return;
    }
    needed.update(
      normalizeBaseCardId(cardId),
      (n) => (cardId: n.cardId, count: n.count + count),
      ifAbsent: () => (cardId: cardId, count: count),
    );
  }

  need(deck.leaderId, 1);
  for (final entry in deck.mainDeck) {
    need(entry.cardId, entry.count);
  }
  return [
    for (final MapEntry(key: baseId, value: n) in needed.entries)
      if (lists.ownedOfBase(baseId) case final owned when owned < n.count)
        MissingCard(cardId: n.cardId, needed: n.count, owned: owned),
  ];
}

/// The counts to change so that everything in [missing] is on the buy list, or
/// on the want list if [onWantList].
///
/// Copies that are already on that list count, so adding the same deck twice
/// adds nothing, and two decks share the copies of a card.
Map<String, CardCounts> addMissingToList(
  List<MissingCard> missing,
  CardLists lists, {
  bool onWantList = false,
}) {
  final changed = <String, CardCounts>{};
  for (final card in missing) {
    final baseId = normalizeBaseCardId(card.cardId);
    final counts = lists[card.cardId];
    final listed = onWantList
        ? lists.wantedOfBase(baseId)
        : lists.toBuyOfBase(baseId);
    final more = card.missing - listed;
    if (more > 0) {
      changed[card.cardId] = onWantList
          ? counts.copyWith(wanted: counts.wanted + more)
          : counts.copyWith(toBuy: counts.toBuy + more);
    }
  }
  return changed;
}
