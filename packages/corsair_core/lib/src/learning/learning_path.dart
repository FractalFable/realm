import 'dart:math' show min;

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../solo_bot.dart';
import 'learning_idea.dart';

/// Cards that a learning deck has at least. A shorter one gets extra copies of
/// its plain cards.
const int minLearningDeckSize = 30;

/// Different cards that one step brings at most, apart from the first step.
const int maxNewCardsPerStep = 3;

/// Fewest different cards to start with.
const int _firstCards = 3;

/// Runs [read], and says that [field] is wrong if it fails. The names of nested
/// fields add up, as in `learning[0].deck`.
T _read<T>(String field, T Function() read) {
  try {
    return read();
  } on _WrongField catch (error) {
    throw _WrongField('$field.${error.field}');
    // The casts of the decoders fail with a TypeError.
    // ignore: avoid_catching_errors
  } on TypeError {
    throw _WrongField(field);
  }
}

List<T> _readList<T, J extends Object>(
  Map<String, Object?> json,
  String field,
  T Function(J json) decode,
) {
  final raw = _read(field, () => json[field] as List<Object?>? ?? const []);
  return [
    for (final (index, item) in raw.indexed)
      _read('$field[$index]', () => decode(item! as J)),
  ];
}

class _WrongField extends FormatException {
  const _WrongField(this.field)
    : super('"$field" is missing or has the wrong type.');

  final String field;
}

/// A trade that makes a finished deck better.
@immutable
class LearningUpgrade {
  /// Creates a [LearningUpgrade].
  LearningUpgrade({
    required List<DeckEntry> cards,
    required List<DeckEntry> replaces,
  }) : cards = List.unmodifiable(cards),
       replaces = List.unmodifiable(replaces);

  /// Decodes what [toJson] wrote.
  factory LearningUpgrade.fromJson(Map<String, Object?> json) =>
      LearningUpgrade(
        cards: _read('cards', () => _entries(json['cards'])),
        replaces: _read('replaces', () => _entries(json['replaces'])),
      );

  /// What comes in.
  final List<DeckEntry> cards;

  /// What goes out, from the deck of the path.
  final List<DeckEntry> replaces;

  /// Names this upgrade by its cards, so that it stays the same one when others
  /// come before it.
  String get id => [
    for (final entry in cards) entry.cardId,
    for (final entry in replaces) '-${entry.cardId}',
  ].join('+');

  /// Encodes this upgrade to JSON.
  Map<String, Object?> toJson() => {
    'cards': [for (final entry in cards) entry.toJson()],
    'replaces': [for (final entry in replaces) entry.toJson()],
  };
}

/// What is wrong with [paths] for the cards of [catalog], or `null`.
String? learningProblem(List<LearningPath> paths, CardCatalog catalog) {
  final ids = <String>{};
  for (final path in paths) {
    if (!ids.add(path.id)) {
      return 'Two learning paths are called "${path.id}".';
    }
    if (path.problems(catalog).firstOrNull case final problem?) {
      return 'Learning path "${path.id}": $problem';
    }
  }
  for (final path in paths) {
    for (final rival in path.rivals) {
      if (!ids.contains(rival)) {
        return 'Learning path "${path.id}": There is no rival "$rival".';
      }
    }
  }
  return null;
}

/// A way to learn the game with one deck: which deck to grow, and how to
/// improve it afterwards. [LearningPlan] splits it into steps.
@immutable
class LearningPath {
  /// Creates a [LearningPath].
  LearningPath({
    required this.id,
    required this.deck,
    this.summary = '',
    List<LearningUpgrade> upgrades = const [],
    List<String> rivals = const [],
    Map<String, String> notes = const {},
  }) : upgrades = List.unmodifiable(upgrades),
       rivals = List.unmodifiable(rivals),
       notes = Map.unmodifiable(notes);

  /// Decodes what [toJson] wrote. Throws a [FormatException] that names the
  /// wrong field, because people write paths by hand.
  factory LearningPath.fromJson(Map<String, Object?> json) => LearningPath(
    id: _read('id', () => json['id']! as String),
    deck: _read(
      'deck',
      () => DeckList.fromJson(json['deck']! as Map<String, Object?>),
    ),
    summary: _read('summary', () => json['summary'] as String? ?? ''),
    upgrades: _readList(json, 'upgrades', LearningUpgrade.fromJson),
    rivals: _readList<String, String>(json, 'rivals', (id) => id),
    notes: _read(
      'notes',
      () => {
        for (final MapEntry(:key, :value)
            in (json['notes'] as Map<String, Object?>? ?? const {}).entries)
          key.trim().toUpperCase(): value! as String,
      },
    ),
  );

  /// Decodes the `learning` of a card pack [json].
  static List<LearningPath> listFromJson(Map<String, Object?> json) =>
      _readList(json, 'learning', LearningPath.fromJson);

  /// Name in the saved progress, so it must not change.
  final String id;

  /// The complete, legal deck that the player builds. Its name is the name of
  /// the path.
  final DeckList deck;

  /// How this deck plays, in a sentence. Helps to choose.
  final String summary;

  /// Upgrades of [deck], one per step.
  final List<LearningUpgrade> upgrades;

  /// IDs of the paths that play against each of the [upgrades], in order. If
  /// empty, all paths take turns, whether their decks are strong or weak.
  final List<String> rivals;

  /// Advice on single cards, by card ID.
  final Map<String, String> notes;

  /// Encodes this path to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'deck': deck.toJson(),
    if (summary.isNotEmpty) 'summary': summary,
    if (upgrades.isNotEmpty)
      'upgrades': [for (final upgrade in upgrades) upgrade.toJson()],
    if (rivals.isNotEmpty) 'rivals': rivals,
    if (notes.isNotEmpty) 'notes': notes,
  };

  /// Why nobody could learn with this path and [catalog], or an empty list.
  List<String> problems(CardCatalog catalog) {
    final problems = [
      for (final issue in validateDeck(deck, catalog)) issue.message,
    ];
    if (id.isEmpty || id.contains('/')) {
      problems.add('A path needs an ID without "/".');
    }
    final left = {for (final entry in deck.mainDeck) entry.cardId: entry.count};
    if (left.length != deck.mainDeck.length) {
      problems.add('The deck lists a card twice.');
    }
    for (final upgrade in upgrades) {
      if (upgrade.cards.isEmpty ||
          upgrade.cards.any((entry) => entry.count <= 0) ||
          _count(upgrade.cards) != _count(upgrade.replaces)) {
        problems.add('An upgrade must bring as many cards as it takes.');
      }
      for (final entry in upgrade.replaces) {
        final rest = (left[entry.cardId] ?? 0) - entry.count;
        left[entry.cardId] = rest;
        if (entry.count <= 0 || rest < 0) {
          problems.add('Upgrades take more ${entry.cardId} than there are.');
        }
      }
    }
    if (rivals.isNotEmpty && rivals.length != upgrades.length) {
      problems.add('A path needs a rival for each upgrade, or none.');
    }
    for (final cardId in notes.keys) {
      if (catalog[cardId] == null) {
        problems.add('There is a note on the unknown card $cardId.');
      }
    }
    if (problems.isNotEmpty) {
      return problems;
    }
    // Each upgrade can be declined, so a card that several bring is counted
    // with all of them.
    return [
      for (final issue in validateDeck(deckWith(upgrades), catalog))
        issue.message,
    ];
  }

  /// [deck] after [accepted] of its [upgrades].
  DeckList deckWith(Iterable<LearningUpgrade> accepted) {
    final counts = {
      for (final entry in deck.mainDeck) entry.cardId: entry.count,
    };
    for (final upgrade in accepted) {
      for (final entry in upgrade.replaces) {
        counts[entry.cardId] = (counts[entry.cardId] ?? 0) - entry.count;
      }
      for (final entry in upgrade.cards) {
        counts[entry.cardId] = (counts[entry.cardId] ?? 0) + entry.count;
      }
    }
    return DeckList(
      name: deck.name,
      leaderId: deck.leaderId,
      mainDeck: [
        for (final MapEntry(:key, :value) in counts.entries)
          if (value > 0) DeckEntry(cardId: key, count: value),
      ],
    );
  }
}

/// How much the bot helps as a teacher in the match of a step.
enum LessonHelp {
  /// The first match: it explains the whole game from the beginning, also to
  /// somebody who has heard it before, and shows each move.
  fromTheStart,

  /// It shows each move, and explains what has not come up before.
  showsMoves,

  /// The player thinks first. It shows its move when they ask, and says what it
  /// thinks of theirs.
  letsThink;

  /// How much a player needs at step [index].
  static LessonHelp at(int index) => switch (index) {
    0 => .fromTheStart,
    1 => .showsMoves,
    _ => .letsThink,
  };
}

/// One lesson with its new cards, and the match after it.
@immutable
class LearningStep {
  LearningStep._({
    required this.topic,
    required this.newCards,
    required this.newIdeas,
    required this.upgrade,
    required this.difficulty,
  });

  /// What this step is about.
  final LearningTopic topic;

  /// The cards that this step unlocks.
  final List<CardDefinition> newCards;

  /// What the player hears about for the first time. Can be empty, for more
  /// cards of a known kind.
  final Set<LearningIdea> newIdeas;

  /// The trade that this step offers, or `null` while the deck still grows.
  final LearningUpgrade? upgrade;

  /// How well the opponent plays.
  final BotDifficulty difficulty;
}

/// The steps of a [LearningPath], worked out from what its cards do: plain
/// cards first, then one topic after the other, then the upgrades.
class LearningPlan {
  /// Plans [path], which must have no [LearningPath.problems] with [catalog].
  LearningPlan(this.path, CardCatalog catalog)
    : leader = catalog.require(path.deck.leaderId) {
    final cards = [
      for (final entry in path.deck.mainDeck) catalog.require(entry.cardId),
    ];
    // Sorting alone is not stable, and the order in the deck is on purpose.
    final sorted = [
      for (final topic in LearningTopic.values)
        ...cards.where((card) => learningTopicOf(card) == topic),
    ];
    var first = sorted
        .takeWhile((card) => learningTopicOf(card) == .basics)
        .length;
    if (first < _firstCards) {
      first = sorted.length < _firstCards ? sorted.length : _firstCards;
    }
    _add(topic: .basics, cards: sorted.sublist(0, first));
    for (var start = first; start < sorted.length;) {
      final topic = learningTopicOf(sorted[start]);
      final group = sorted
          .skip(start)
          .take(maxNewCardsPerStep)
          .takeWhile((card) => learningTopicOf(card) == topic)
          .toList();
      _add(topic: topic, cards: group);
      start += group.length;
    }
    growingSteps = steps.length;
    for (final upgrade in path.upgrades) {
      final news = [
        for (final entry in upgrade.cards) catalog.require(entry.cardId),
      ];
      final topics = news.map(learningTopicOf).map((topic) => topic.index);
      _add(
        topic: LearningTopic.values[topics.reduce((a, b) => a > b ? a : b)],
        cards: news,
        upgrade: upgrade,
      );
    }
  }

  final _known = <LearningIdea>{};

  /// What is planned.
  final LearningPath path;

  /// The Leader of the deck, from the first step on.
  final CardDefinition leader;

  /// All steps, in order. Never empty.
  final List<LearningStep> steps = [];

  /// How many of [steps] it takes until the deck is complete.
  late final int growingSteps;

  void _add({
    required LearningTopic topic,
    required List<CardDefinition> cards,
    LearningUpgrade? upgrade,
  }) {
    final index = steps.length;
    final ideas = {
      // What every match has, whatever the cards say.
      if (index == 0) ...const <LearningIdea>{
        .turn,
        .attackLeader,
        .attachEnergy,
      },
      if (index == 1) LearningIdea.counterFromHand,
      if (index == 2 && leader.abilities.isNotEmpty) LearningIdea.leaderAbility,
      for (final card in cards) ...learningIdeasOf(card),
    };
    steps.add(
      LearningStep._(
        topic: topic,
        newCards: List.unmodifiable(cards),
        newIdeas: Set.unmodifiable(ideas.difference(_known)),
        upgrade: upgrade,
        difficulty: .planning,
      ),
    );
    _known.addAll(ideas);
  }

  /// The deck for step [index], without the upgrades whose
  /// [LearningUpgrade.id] is in [declined].
  DeckList deckAt(int index, {Set<String> declined = const {}}) {
    if (index >= growingSteps - 1) {
      return path.deckWith([
        for (var i = growingSteps; i <= index && i < steps.length; i++)
          if (steps[i].upgrade case final upgrade?
              when !declined.contains(upgrade.id))
            upgrade,
      ]);
    }
    return _growingDeck({
      for (final step in steps.take(index + 1))
        for (final card in step.newCards) card.id,
    });
  }

  /// The deck of somebody else who learns this path and knows as much as a
  /// player at [index] of [other].
  DeckList deckLike(LearningPlan other, int index) {
    final upgrade = index - other.growingSteps;
    if (upgrade >= 0) {
      // The bot has just become better, so its deck starts simple again.
      final upgrades = other.path.upgrades.length;
      return deckAt((upgrade + 1) * (growingSteps - 1) ~/ upgrades);
    }
    final topic = other.steps[index].topic;
    return _growingDeck({
      for (final card in steps.first.newCards) card.id,
      for (final step in steps.take(growingSteps))
        if (step.topic.index <= topic.index)
          for (final card in step.newCards) card.id,
    });
  }

  /// The part of the deck with [cardIds], plus extra copies of its first cards
  /// up to [minLearningDeckSize].
  DeckList _growingDeck(Set<String> cardIds) {
    final counts = {
      for (final entry in path.deck.mainDeck)
        if (cardIds.contains(entry.cardId)) entry.cardId: entry.count,
    };
    final first = [for (final card in steps.first.newCards) card.id];
    // A game with small decks has no bigger ones for learning.
    final least = min(minLearningDeckSize, path.deck.mainDeckCount);
    var missing = least - counts.values.fold(0, (a, b) => a + b);
    for (var i = 0; missing > 0; i++, missing--) {
      counts.update(first[i % first.length], (count) => count + 1);
    }
    return DeckList(
      name: path.deck.name,
      leaderId: path.deck.leaderId,
      mainDeck: [
        for (final MapEntry(:key, :value) in counts.entries)
          DeckEntry(cardId: key, count: value),
      ],
    );
  }
}

List<DeckEntry> _entries(Object? json) => [
  for (final raw in json! as List<Object?>)
    DeckEntry.fromJson(raw! as Map<String, Object?>),
];

int _count(List<DeckEntry> entries) =>
    entries.fold(0, (sum, entry) => sum + entry.count);
