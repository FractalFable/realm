import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import 'card_upgrade.dart';
import 'default_voyage.dart';
import 'place_picture.dart';
import 'voyage_json.dart';
import 'voyage_progress.dart';

/// Which cards of a deck a [Treasure] improves.
@immutable
class CardMatcher {
  /// Creates a [CardMatcher]. Whatever is `null` doesn't matter.
  const CardMatcher({this.type, this.maxCost, this.minCost, this.trait});

  /// Reads a matcher from a pack file.
  factory CardMatcher.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'type', 'maxCost', 'minCost', 'trait', //
    });
    return CardMatcher(
      type: json['type'] == null
          ? null
          : read.choice('type', CardType.values, .character),
      maxCost: json['maxCost'] == null ? null : read.number('maxCost'),
      minCost: json['minCost'] == null ? null : read.number('minCost'),
      trait: read.optionalText('trait'),
    );
  }

  /// The only type that it finds.
  final CardType? type;

  /// The highest printed cost.
  final int? maxCost;

  /// The lowest printed cost.
  final int? minCost;

  /// A trait that the card must have.
  final String? trait;

  /// Whether [card], as printed, is one of them. A Leader never is.
  bool matches(CardDefinition card) =>
      card.type != .leader &&
      (type == null || card.type == type) &&
      (maxCost == null || card.cost! <= maxCost!) &&
      (minCost == null || card.cost! >= minCost!) &&
      (trait == null || card.traits.contains(trait));
}

/// Something that helps for the whole voyage. Opponents can have some, too.
@immutable
class Treasure {
  /// Creates a [Treasure].
  const Treasure({
    required this.id,
    required this.name,
    required this.text,
    this.isRare = false,
    this.extraCards = 0,
    this.extraEnergy = 0,
    this.moreEnergy = 0,
    this.leader,
    this.cards,
    this.matcher = const CardMatcher(),
    this.gold = 0,
    this.lives = 0,
    this.goldPerFight = 0,
    this.extraOffers = 0,
    this.picture = const [],
  });

  /// Reads a treasure from a pack file.
  factory Treasure.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'id', 'name', 'text', 'isRare', 'extraCards', 'extraEnergy', //
      'moreEnergy',
      'leader',
      'cards',
      'matcher',
      'gold',
      'lives',
      'goldPerFight',
      'extraOffers',
      'picture',
    });
    final id = read.id('id');
    CardUpgrade? upgrade(String key) => switch (read.object(key)) {
      null => null,
      // Upgraded cards are named after the treasure, so there is only one ID.
      final json when json.containsKey('id') => throw FormatException(
        '$where.$key: unknown key "id"',
      ),
      final json => CardUpgrade.fromJson({
        'name': read.text('name'),
        'text': read.text('text'),
        ...json,
        'id': id,
      }, '$where.$key'),
    };
    return Treasure(
      id: id,
      name: read.text('name'),
      text: read.text('text'),
      isRare: read.flag('isRare'),
      extraCards: read.number('extraCards', min: 0, max: 3),
      extraEnergy: read.number('extraEnergy', min: 0, max: 5),
      moreEnergy: read.number('moreEnergy', min: 0, max: 10),
      leader: upgrade('leader'),
      cards: upgrade('cards'),
      matcher: CardMatcher.fromJson(
        read.object('matcher') ?? const {},
        '$where.matcher',
      ),
      gold: read.number('gold', min: 0),
      lives: read.number('lives', min: 0, max: 3),
      goldPerFight: read.number('goldPerFight', min: 0),
      extraOffers: read.number('extraOffers', min: 0, max: 2),
      picture: List.unmodifiable([
        for (final (index, shape) in read.objects('picture').indexed)
          PlaceShape.fromJson(shape, '$where.picture[$index]'),
      ]),
    );
  }

  /// Differs from all other treasures.
  final String id;

  /// What it is called.
  final String name;

  /// What it does.
  final String text;

  /// Whether only bosses leave it behind.
  final bool isRare;

  /// Cards on top of the opening hand.
  final int extraCards;

  /// Energy before the first turn.
  final int extraEnergy;

  /// How much more Energy its owner can have at the end of a long fight.
  final int moreEnergy;

  /// What it changes about the Leader.
  final CardUpgrade? leader;

  /// What it changes about the cards that [matcher] finds.
  final CardUpgrade? cards;

  /// The cards that [cards] is for.
  final CardMatcher matcher;

  /// Gold, once.
  final int gold;

  /// Lives, once.
  final int lives;

  /// More gold after each fight.
  final int goldPerFight;

  /// More cards to choose from after each fight.
  final int extraOffers;

  /// What it looks like, from the back to the front, in a square from -1 to 1.
  /// What goes beyond 1.1 has no room for its edge. Empty if nobody has drawn it.
  final List<PlaceShape> picture;

  /// This treasure, where the text calls Energy [energy].
  Treasure withWord(String energy) => _copyWith(
    text: text.replaceAll('Energy', energy),
    leader: leader?.withWord(energy),
    cards: cards?.withWord(energy),
  );

  /// This treasure, looking like [picture].
  Treasure withPicture(List<PlaceShape> picture) => _copyWith(picture: picture);

  /// This treasure with the picture that it has in the voyages of [catalog].
  /// Those of a match on another device come without one.
  Treasure picturedIn(CardCatalog catalog) {
    // The same ones as in a VoyageEngine: only one pack brings a voyage.
    final given =
        catalog.packs
            .map((pack) => pack.voyage)
            .nonNulls
            .firstOrNull
            ?.treasures ??
        const [];
    final known = (given.isEmpty ? defaultTreasures : given)
        .where((other) => other.id == id)
        .firstOrNull;
    return known == null ? this : withPicture(known.picture);
  }

  Treasure _copyWith({
    String? text,
    CardUpgrade? leader,
    CardUpgrade? cards,
    List<PlaceShape>? picture,
  }) => Treasure(
    id: id,
    name: name,
    text: text ?? this.text,
    isRare: isRare,
    extraCards: extraCards,
    extraEnergy: extraEnergy,
    moreEnergy: moreEnergy,
    leader: leader ?? this.leader,
    cards: cards ?? this.cards,
    matcher: matcher,
    gold: gold,
    lives: lives,
    goldPerFight: goldPerFight,
    extraOffers: extraOffers,
    picture: picture ?? this.picture,
  );

  /// Whether it does something in a fight, and so also for an opponent.
  bool get helpsInFights =>
      extraCards > 0 ||
      extraEnergy > 0 ||
      moreEnergy > 0 ||
      leader != null ||
      cards != null;
}

/// One of the seas that a voyage crosses.
@immutable
class VoyageSea {
  /// Creates a [VoyageSea].
  const VoyageSea({required this.name, this.islands = const []});

  /// Reads a sea from a pack file.
  factory VoyageSea.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {'name', 'islands'});
    final islands = [for (final name in read.texts('islands')) name.trim()];
    if (islands.contains('') || islands.toSet().length < islands.length) {
      throw FormatException('$where.islands: each island needs its own name');
    }
    return VoyageSea(name: read.text('name'), islands: islands);
  }

  /// What it is called.
  final String name;

  /// Names for its islands. Each voyage takes some of them, in any order,
  /// and others if there are not enough.
  final List<String> islands;
}

/// How hard a place on the map is.
enum FightKind {
  /// A normal opponent.
  fight,

  /// A stronger one, who guards a treasure.
  elite,

  /// The end of a sea.
  boss,
}

/// Somebody to fight.
@immutable
class VoyageOpponent {
  /// Creates a [VoyageOpponent].
  const VoyageOpponent({
    required this.id,
    required this.name,
    required this.leaderId,
    this.kind = .fight,
    this.sea,
    this.level = 1,
    this.text,
    this.island,
    this.deck,
    this.treasures = const [],
  });

  /// Reads an opponent from a pack file.
  factory VoyageOpponent.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'id', 'name', 'leaderId', 'kind', 'sea', 'text', 'island', 'deck', //
      'treasures', 'level',
    });
    final leaderId = read.text('leaderId').toUpperCase();
    return VoyageOpponent(
      id: read.id('id'),
      name: read.text('name'),
      leaderId: leaderId,
      kind: read.choice('kind', FightKind.values, .fight),
      sea: json['sea'] == null
          ? null
          : read.number('sea', min: 1, max: voyageSeas),
      level: read.number('level', fallback: 1, min: 1, max: maxVoyageLevel),
      text: read.optionalText('text'),
      island: read.optionalText('island'),
      deck: json['deck'] == null ? null : read.deck('deck'),
      treasures: read.texts('treasures'),
    );
  }

  /// Differs from all other opponents.
  final String id;

  /// What they are called.
  final String name;

  /// Their Leader.
  final String leaderId;

  /// How strong they are meant to be.
  final FightKind kind;

  /// The only sea where they are, from 1, or `null` for all.
  final int? sea;

  /// The first level of difficulty on which they turn up.
  final int level;

  /// What they say, or are known for.
  final String? text;

  /// The name of the island where they are, or `null` for any.
  final String? island;

  /// Their cards, or `null` for a deck made from the pool.
  final List<DeckEntry>? deck;

  /// IDs of treasures that they always have.
  final List<String> treasures;
}

/// What happens if a player chooses one way out of a [VoyageEncounter].
@immutable
class EncounterChoice {
  /// Creates an [EncounterChoice].
  const EncounterChoice({
    required this.label,
    this.gold = 0,
    this.lives = 0,
    this.treasures = 0,
    this.customCards = 0,
    this.cards = 0,
    this.upgrades = 0,
    this.lostCards = 0,
    this.chance = 100,
    this.otherwise,
  }) : assert(
         (chance == 100) == (otherwise == null),
         'Something else happens if and only if luck decides.',
       );

  /// Reads a choice from a pack file.
  factory EncounterChoice.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'label', 'gold', 'lives', 'treasures', 'customCards', 'cards', //
      'upgrades', 'lostCards', 'chance', 'otherwise',
    });
    final label = read.text('label');
    final chance = read.number('chance', fallback: 100, min: 1, max: 100);
    final otherwise = read.object('otherwise');
    if ((chance == 100) != (otherwise == null)) {
      throw FormatException(
        '$where: "chance" under 100 and "otherwise" need each other',
      );
    }
    for (final key in const ['label', 'chance', 'otherwise']) {
      if (otherwise?.containsKey(key) ?? false) {
        throw FormatException('$where.otherwise: unknown key "$key"');
      }
    }
    return EncounterChoice(
      label: label,
      chance: chance,
      otherwise: otherwise == null
          ? null
          : .fromJson({...otherwise, 'label': label}, '$where.otherwise'),
      gold: read.number('gold'),
      lives: read.number('lives', min: -1, max: 3),
      treasures: read.number('treasures', min: 0, max: 2),
      customCards: read.number('customCards', min: 0, max: 3),
      cards: read.number('cards', min: 0, max: 3),
      upgrades: read.number('upgrades', min: 0, max: 5),
      lostCards: read.number('lostCards', min: 0, max: 3),
    );
  }

  /// What the player does. The app adds what they get and pay.
  final String label;

  /// Gold won, or lost if negative. Nobody can choose it without enough gold.
  final int gold;

  /// Lives won, or lost if negative. Nobody can choose to lose the last one.
  final int lives;

  /// Random treasures.
  final int treasures;

  /// Random custom cards, two copies of each.
  final int customCards;

  /// Random normal cards, two copies of each.
  final int cards;

  /// Upgrades of random cards.
  final int upgrades;

  /// Random cards that leave the deck, with all their copies.
  final int lostCards;

  /// How likely this is, in percent. If it doesn't happen, [otherwise] does.
  final int chance;

  /// What happens without luck, or `null` if luck has no part in it.
  final EncounterChoice? otherwise;

  /// Whether it costs nothing, so that everybody can choose it.
  bool get isFree =>
      gold >= 0 && lives >= 0 && lostCards == 0 && (otherwise?.isFree ?? true);

  /// Whether the player gets anything.
  bool get promises =>
      gold > 0 || lives > 0 || treasures + customCards + cards + upgrades > 0;
}

/// A little story with a choice.
@immutable
class const VoyageEncounter({
  required final String id,
  required final String title,
  required final String text,
  required final List<EncounterChoice> choices,

  /// The name of the island where it happens, or `null` for any.
  final String? place,
}) {
  /// Reads an encounter from a pack file.
  factory VoyageEncounter.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'id', 'title', 'text', 'choices', 'place', //
    });
    final choices = [
      for (final (index, choice) in read.objects('choices').indexed)
        EncounterChoice.fromJson(choice, '$where.choices[$index]'),
    ];
    // One that costs a card for something may not be possible, if there is
    // nothing left to give.
    if (!choices.any(
      (choice) =>
          choice.isFree ||
          (choice.gold >= 0 && choice.lives >= 0 && !choice.promises),
    )) {
      throw FormatException('$where: one choice has to be free');
    }
    return VoyageEncounter(
      id: read.id('id'),
      title: read.text('title'),
      text: read.text('text'),
      choices: choices,
      place: read.optionalText('place'),
    );
  }
}

/// How many seas a voyage crosses.
const int voyageSeas = 3;

/// Fewest cards that a deck may shrink to, so that nobody runs out of cards.
const int minVoyageDeckSize = 30;

/// Everything that a voyage can bring, apart from the normal cards.
@immutable
class VoyageContent {
  /// Creates a [VoyageContent].
  const VoyageContent({
    this.pool = const {},
    this.leaders = const [],
    this.cards = const [],
    this.upgrades = const {},
    this.treasures = const [],
    this.opponents = const [],
    this.encounters = const [],
    this.seas = const [],
    this.starts = const {},
    this.places = const {},
    this._source,
  });

  /// Reads the `voyage` part of a pack file.
  ///
  /// Throws a [FormatException] that says what is wrong with it.
  factory VoyageContent.fromJson(Map<String, Object?> json) {
    final read = VoyageReader(json, 'voyage', const {
      'pool', 'leaders', 'cards', 'upgrades', 'treasures', 'opponents', //
      'encounters', 'seas', 'starts', 'places',
    });
    List<T> list<T>(
      String key,
      T Function(Map<String, Object?> json, String where) from,
      String Function(T item) idOf,
    ) {
      final ids = <String>{};
      return List.unmodifiable([
        for (final (index, item) in read.objects(key).indexed)
          () {
            final value = from(item, 'voyage.$key[$index]');
            if (!ids.add(idOf(value))) {
              throw FormatException('voyage.$key: "${idOf(value)}" twice');
            }
            return value;
          }(),
      ]);
    }

    final upgrades = VoyageReader.byCard(
      read.object('upgrades') ?? const {},
      'voyage.upgrades',
    );
    final starts = VoyageReader.byCard(
      read.object('starts') ?? const {},
      'voyage.starts',
    );
    final places = VoyageReader.byCard(
      read.object('places') ?? const {},
      'voyage.places',
    );
    return VoyageContent(
      source: json,
      pool: {for (final id in read.texts('pool')) id.toUpperCase()},
      leaders: [for (final id in read.texts('leaders')) id.toUpperCase()],
      cards: list(
        'cards',
        (json, where) => VoyageReader(
          json,
          where,
          CardDefinition.jsonKeys,
        ).guard('card', () => CardDefinition.fromJson(json)),
        (card) => card.id,
      ),
      upgrades: {
        for (final cardId in upgrades.json.keys)
          cardId.toUpperCase(): [
            for (final (index, item) in upgrades.objects(cardId).indexed)
              CardUpgrade.fromJson(item, 'voyage.upgrades.$cardId[$index]'),
          ],
      },
      treasures: list('treasures', Treasure.fromJson, (item) => item.id),
      opponents: list('opponents', VoyageOpponent.fromJson, (item) => item.id),
      encounters: list(
        'encounters',
        VoyageEncounter.fromJson,
        (item) => item.id,
      ),
      seas: list('seas', VoyageSea.fromJson, (item) => item.name),
      starts: {
        for (final leaderId in starts.json.keys)
          leaderId.toUpperCase(): starts.deck(leaderId),
      },
      places: {
        for (final name in places.json.keys)
          name.trim(): .fromJson(
            places.object(name) ?? const {},
            'voyage.places.$name',
          ),
      },
    );
  }

  /// IDs of the normal cards and Leaders that take part. Empty for all that the
  /// engine can play.
  final Set<String> pool;

  /// IDs of the Leaders to start with. Empty for all with enough cards.
  final List<String> leaders;

  /// Cards that exist only in voyages, usually far too strong. A Leader among
  /// them that an opponent has is for the player once it is beaten. One that no
  /// opponent has is for players from the start.
  final List<CardDefinition> cards;

  /// Upgrades for single cards, by the ID of the card. They are always among
  /// those offered.
  final Map<String, List<CardUpgrade>> upgrades;

  /// What players can find.
  final List<Treasure> treasures;

  /// Whom they can meet. If nobody fits a place, any Leader is there.
  final List<VoyageOpponent> opponents;

  /// What can happen on the way.
  final List<VoyageEncounter> encounters;

  /// The names on the map, from the first sea to the last.
  final List<VoyageSea> seas;

  /// The first deck of a run, by the ID of its Leader. The others get one made
  /// from the pool.
  final Map<String, List<DeckEntry>> starts;

  /// How islands look, by name. The others look like what waits there.
  final Map<String, PlacePicture> places;

  final Map<String, Object?>? _source;

  /// What [VoyageContent.fromJson] read. Content that was made in code cannot be
  /// written to a file.
  Map<String, Object?> toJson() =>
      _source ?? (throw StateError('This content is not from a file.'));

  /// The first thing in here that doesn't fit [catalog] or the rest, as a
  /// message, or `null` if all is well.
  String? problemWith(CardCatalog catalog) {
    final treasureIds = {for (final treasure in treasures) treasure.id};
    final standardIds = {for (final upgrade in standardUpgrades) upgrade.id};
    final takenIds = {
      ...treasureIds,
      ...standardIds,
      // They stand in for those that a pack leaves out.
      if (treasures.isEmpty)
        for (final treasure in defaultTreasures) treasure.id,
    };
    final custom = {for (final card in cards) card.id: card};
    bool isLeader(String id) => catalog[id]?.type == .leader;
    for (final id in pool) {
      if (catalog[id] == null) {
        return 'voyage.pool: there is no card $id';
      }
    }
    for (final id in leaders) {
      if (!isLeader(id)) {
        return 'voyage.leaders: there is no Leader $id';
      }
    }
    for (final card in cards) {
      if (catalog[card.id] != null) {
        return 'voyage.cards: ${card.id} is also a normal card';
      }
    }
    for (final MapEntry(key: id, :value) in upgrades.entries) {
      if (catalog[id] == null && !custom.containsKey(id)) {
        return 'voyage.upgrades: there is no card $id';
      }
      final ownIds = {for (final upgrade in value) upgrade.id};
      // The ID of an upgraded card is made of these, so each needs one meaning.
      if (ownIds.length < value.length || ownIds.any(takenIds.contains)) {
        return 'voyage.upgrades.$id: an ID is taken already';
      }
      // One by one, as a run does: one that replaces abilities would hide what
      // is wrong with those of another.
      for (final upgrade in value) {
        if (_refusal(catalog[id] ?? custom[id]!, upgrade) case final problem?) {
          return 'voyage.upgrades.$id: $problem';
        }
      }
    }
    for (final treasure in treasures) {
      final where = 'voyage.treasures.${treasure.id}';
      if (standardIds.contains(treasure.id)) {
        return '$where: this ID is taken already';
      }
      for (final (type, upgrade) in [
        (CardType.leader, treasure.leader),
        for (final type in CardType.values)
          if (type != .leader && (treasure.matcher.type ?? type) == type)
            (type, treasure.cards),
      ]) {
        if (upgrade == null) {
          continue;
        }
        // Any card will do, because whether it can have an ability depends only
        // on its type. The real ones can come from another pack.
        final example = CardDefinition(
          id: 'ANY',
          name: 'Any ${type.name}',
          type: type,
          colors: const {.red},
          cost: type == .leader ? null : 1,
          power: 1000,
          life: type == .leader ? 5 : null,
        );
        if (_refusal(example, upgrade) case final problem?) {
          return '$where: $problem';
        }
      }
    }
    for (final opponent in opponents) {
      final where = 'voyage.opponents.${opponent.id}';
      if (!isLeader(opponent.leaderId) &&
          custom[opponent.leaderId]?.type != .leader) {
        return '$where: there is no Leader ${opponent.leaderId}';
      }
      if (opponent.deck case final deck?) {
        if (_deckProblem(deck, min: 40, max: 100, (id) {
              return catalog[id] ?? custom[id];
            })
            case final problem?) {
          return '$where: $problem';
        }
      }
      for (final id in opponent.treasures) {
        if (!treasureIds.contains(id)) {
          return '$where: there is no treasure $id';
        }
      }
    }
    for (final MapEntry(key: id, value: deck) in starts.entries) {
      if (!isLeader(id) && custom[id]?.type != .leader) {
        return 'voyage.starts: there is no Leader $id';
      }
      if (_deckProblem(
            deck,
            min: minVoyageDeckSize,
            max: 60,
            (id) => catalog[id],
          )
          case final problem?) {
        return 'voyage.starts.$id: $problem';
      }
    }
    return null;
  }

  /// What is wrong with [deck], or `null` if nothing is.
  static String? _deckProblem(
    List<DeckEntry> deck,
    CardDefinition? Function(String id) card, {
    required int min,
    required int max,
  }) {
    final ids = <String>{};
    for (final DeckEntry(cardId: id, :count) in deck) {
      if (card(id)?.type case null || .leader) {
        return '$id cannot be in a deck';
      }
      if (!ids.add(id)) {
        return '$id is in the deck twice';
      }
      if (count < 1 || count > 100) {
        return 'a deck has from 1 to 100 copies of a card';
      }
    }
    final size = deck.fold(0, (sum, entry) => sum + entry.count);
    return size < min || size > max
        ? 'the deck needs from $min to $max cards'
        : null;
  }

  /// Why [card] cannot have [upgrade], or `null` if it can.
  static String? _refusal(CardDefinition card, CardUpgrade upgrade) {
    try {
      upgradedCard(card, [upgrade]);
      return null;
      // This is how a card refuses an ability.
      // ignore: avoid_catching_errors
    } on ArgumentError catch (error) {
      return '${card.name} cannot have it: ${error.message}';
    }
  }
}
