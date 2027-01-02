import 'package:meta/meta.dart';

/// Where a player is in a voyage, and what they have to decide.
@immutable
sealed class VoyageStop {
  const VoyageStop();

  /// Decodes what [toJson] wrote.
  factory VoyageStop.fromJson(Map<String, Object?> json) =>
      switch (json['kind']) {
        'map' => const OnMap(),
        'fight' => BeforeFight(lost: json['lost']! as int),
        'reward' => AtReward(
          gold: json['gold']! as int,
          cards: _texts(json['cards']),
          treasures: _texts(json['treasures']),
        ),
        'market' => AtMarket(
          cards: _texts(json['cards']),
          treasures: _texts(json['treasures']),
          hasUpgrade: json['hasUpgrade']! as bool,
          hasRemoval: json['hasRemoval']! as bool,
        ),
        'harbor' => const AtHarbor(),
        'encounter' => AtEncounter(json['id']! as String),
        'news' => AfterEncounter(
          _texts(json['news']),
          // Older runs do not have them.
          cards: _texts(json['cards'] ?? const <Object?>[]),
          treasures: _texts(json['treasures'] ?? const <Object?>[]),
          lostUpgrades: {
            if (json['lostUpgrades'] case final Map<String, Object?> lost)
              for (final MapEntry(:key, :value) in lost.entries)
                key: _texts(value),
          },
        ),
        'over' => VoyageOver(hasWon: json['hasWon']! as bool),
        final other => throw FormatException('Not a stop: $other'),
      };

  /// Encodes this stop to JSON.
  Map<String, Object?> toJson();
}

List<String> _texts(Object? json) =>
    List.unmodifiable((json! as List<Object?>).cast<String>());

/// Chooses where to go next.
final class OnMap extends VoyageStop {
  const OnMap();

  @override
  Map<String, Object?> toJson() => {'kind': 'map'};
}

/// Has met an opponent, and may be in the middle of the fight.
final class BeforeFight extends VoyageStop {
  const BeforeFight({this.lost = 0});

  /// How often this opponent has won already.
  final int lost;

  @override
  Map<String, Object?> toJson() => {'kind': 'fight', 'lost': lost};
}

/// Chooses at most one of [cards] and one of [treasures].
final class AtReward extends VoyageStop {
  const AtReward({
    required this.gold,
    required this.cards,
    required this.treasures,
  });

  /// The gold that is already in the purse.
  final int gold;

  /// IDs of the cards on offer. Empty once the player has chosen.
  final List<String> cards;

  /// IDs of the treasures on offer. Empty once the player has chosen.
  final List<String> treasures;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'reward',
    'gold': gold,
    'cards': cards,
    'treasures': treasures,
  };
}

/// Buys things.
final class AtMarket extends VoyageStop {
  const AtMarket({
    required this.cards,
    required this.treasures,
    this.hasUpgrade = true,
    this.hasRemoval = true,
  });

  /// IDs of the cards for sale.
  final List<String> cards;

  /// IDs of the treasures for sale.
  final List<String> treasures;

  /// Whether the market still sells its one upgrade.
  final bool hasUpgrade;

  /// Whether the market still takes one card out of the deck.
  final bool hasRemoval;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'market',
    'cards': cards,
    'treasures': treasures,
    'hasUpgrade': hasUpgrade,
    'hasRemoval': hasRemoval,
  };
}

/// Chooses one: a life, an upgrade, or a card less.
final class AtHarbor extends VoyageStop {
  const AtHarbor();

  @override
  Map<String, Object?> toJson() => {'kind': 'harbor'};
}

/// Reads a story and chooses a way out.
final class AtEncounter extends VoyageStop {
  const AtEncounter(this.id);

  /// Which encounter.
  final String id;

  @override
  Map<String, Object?> toJson() => {'kind': 'encounter', 'id': id};
}

/// Reads what came of an encounter.
final class AfterEncounter extends VoyageStop {
  const AfterEncounter(
    this.news, {
    this.cards = const [],
    this.treasures = const [],
    this.lostUpgrades = const {},
  });

  /// What the player won and lost, a sentence each, apart from [treasures].
  final List<String> news;

  /// The cards that joined the deck or got better.
  final List<String> cards;

  /// IDs of the treasures that the player found. Older runs name them in [news]
  /// instead.
  final List<String> treasures;

  /// The IDs of the upgrades of each card that left the deck, if it had some.
  /// Older runs do not have them.
  final Map<String, List<String>> lostUpgrades;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'news',
    'news': news,
    if (cards.isNotEmpty) 'cards': cards,
    if (treasures.isNotEmpty) 'treasures': treasures,
    if (lostUpgrades.isNotEmpty) 'lostUpgrades': lostUpgrades,
  };
}

/// Has beaten the last boss, or lost the last life. A survival run only ends
/// with the last life.
final class VoyageOver extends VoyageStop {
  const VoyageOver({required this.hasWon});

  /// Whether the last boss fell.
  final bool hasWon;

  @override
  Map<String, Object?> toJson() => {'kind': 'over', 'hasWon': hasWon};
}

/// One voyage, from the choice of a Leader to its end.
@immutable
class VoyageRun {
  /// Creates a [VoyageRun].
  VoyageRun({
    required this.seed,
    required this.leaderId,
    required Map<String, int> deck,
    required this.lives,
    required this.gold,
    Map<String, int> joined = const {},
    this.level = 1,
    this.isSurvival = false,
    Map<String, List<String>> upgrades = const {},
    List<String> treasures = const [],
    this.sea = 1,
    this.row = -1,
    this.column,
    List<int> path = const [],
    this.stop = const OnMap(),
    this.wins = 0,
    this.beaten,
  }) : deck = Map.unmodifiable(deck),
       joined = Map.unmodifiable(joined),
       upgrades = Map.unmodifiable({
         for (final MapEntry(:key, :value) in upgrades.entries)
           key: List<String>.unmodifiable(value),
       }),
       treasures = List.unmodifiable(treasures),
       path = List.unmodifiable(path);

  /// Decodes what [toJson] wrote. Throws if [json] is something else.
  factory VoyageRun.fromJson(Map<String, Object?> json) => VoyageRun(
    seed: json['seed']! as int,
    leaderId: json['leaderId']! as String,
    deck: (json['deck']! as Map<String, Object?>).cast<String, int>(),
    // Older runs do not have it.
    joined: (json['joined'] as Map<String, Object?>? ?? const {})
        .cast<String, int>(),
    lives: json['lives']! as int,
    gold: json['gold']! as int,
    // Older runs do not have it.
    level: json['level'] as int? ?? 1,
    isSurvival: json['isSurvival'] as bool? ?? false,
    upgrades: {
      for (final MapEntry(:key, :value)
          in (json['upgrades']! as Map<String, Object?>).entries)
        key: _texts(value),
    },
    treasures: _texts(json['treasures']),
    sea: json['sea']! as int,
    row: json['row']! as int,
    column: json['column'] as int?,
    // Older runs do not have it.
    path: (json['path'] as List<Object?>? ?? const []).cast<int>(),
    stop: VoyageStop.fromJson(json['stop']! as Map<String, Object?>),
    wins: json['wins']! as int,
    beaten: json['beaten'] as String?,
  );

  /// Decides everything that is random, so opening the app again changes
  /// nothing.
  final int seed;

  /// The Leader, as printed.
  final String leaderId;

  /// Copies of each card by its printed ID, in the order in which they came.
  final Map<String, int> deck;

  /// After how many won fights the newest copy of a card came. Those from the
  /// start, and those of older runs, are missing.
  final Map<String, int> joined;

  /// IDs of the upgrades of a card, which count for all of its copies.
  final Map<String, List<String>> upgrades;

  /// IDs of the treasures found so far.
  final List<String> treasures;

  /// How many fights may still be lost, plus one.
  final int lives;

  /// Money for the market.
  final int gold;

  /// How hard the voyage is, from 1 to `maxVoyageLevel`.
  final int level;

  /// Whether one sea follows the other until the last life is lost, instead of
  /// only `voyageSeas` of them.
  final bool isSurvival;

  /// Number of the sea, from 1.
  final int sea;

  /// The row on the map, or -1 at the start of a sea.
  final int row;

  /// The place in [row].
  final int? column;

  /// The places on the way through this sea, one for each row up to [row]. Empty
  /// if a run is older than this list.
  final List<int> path;

  /// What the player is doing there.
  final VoyageStop stop;

  /// Fights won.
  final int wins;

  /// The Leader of the opponent who was beaten at this place, or `null` if none
  /// was, or if the run is older than this.
  final String? beaten;

  /// How many cards the deck has.
  int get deckSize => deck.values.fold(0, (sum, count) => sum + count);

  /// This run with other values.
  VoyageRun copyWith({
    Map<String, int>? deck,
    Map<String, int>? joined,
    Map<String, List<String>>? upgrades,
    List<String>? treasures,
    int? lives,
    int? gold,
    VoyageStop? stop,
    int? wins,
    String? beaten,
  }) => VoyageRun(
    seed: seed,
    leaderId: leaderId,
    deck: deck ?? this.deck,
    joined: joined ?? this.joined,
    upgrades: upgrades ?? this.upgrades,
    treasures: treasures ?? this.treasures,
    lives: lives ?? this.lives,
    gold: gold ?? this.gold,
    level: level,
    isSurvival: isSurvival,
    sea: sea,
    row: row,
    column: column,
    path: path,
    stop: stop ?? this.stop,
    wins: wins ?? this.wins,
    beaten: beaten ?? this.beaten,
  );

  /// This run at another place, with [stop] to do there.
  VoyageRun movedTo({
    required int sea,
    required int row,
    required int? column,
    required VoyageStop stop,
  }) => VoyageRun(
    seed: seed,
    leaderId: leaderId,
    deck: deck,
    joined: joined,
    upgrades: upgrades,
    treasures: treasures,
    lives: lives,
    gold: gold,
    level: level,
    isSurvival: isSurvival,
    sea: sea,
    row: row,
    column: column,
    path: [
      // Without a gap, or not at all.
      if (column != null && path.length == row) ...[...path, column],
    ],
    stop: stop,
    wins: wins,
  );

  /// Encodes this run to JSON.
  Map<String, Object?> toJson() => {
    'seed': seed,
    'leaderId': leaderId,
    'deck': deck,
    if (joined.isNotEmpty) 'joined': joined,
    'upgrades': upgrades,
    'treasures': treasures,
    'lives': lives,
    'gold': gold,
    if (level > 1) 'level': level,
    if (isSurvival) 'isSurvival': true,
    'sea': sea,
    'row': row,
    'column': column,
    if (path.isNotEmpty) 'path': path,
    'stop': stop.toJson(),
    'wins': wins,
    'beaten': ?beaten,
  };
}
