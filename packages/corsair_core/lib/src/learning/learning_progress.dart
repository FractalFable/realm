import 'dart:math';

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../deck.dart';
import '../solo_bot.dart';
import 'learning_idea.dart';
import 'learning_path.dart';

/// Lost matches on one step after which the player is offered help.
const int lossesBeforeHelp = 2;

/// Cards that a player with help draws at the start on top of the usual ones.
const int helpCards = 2;

/// How far somebody is on one [LearningPath].
@immutable
class PathProgress {
  /// Creates a [PathProgress].
  PathProgress({
    this.stepsWon = 0,
    this.losses = 0,
    this.matches = 0,
    Set<String> declined = const {},
  }) : declined = Set.unmodifiable(declined);

  /// Decodes what [toJson] wrote.
  factory PathProgress.fromJson(Map<String, Object?> json) => PathProgress(
    stepsWon: _count(json['stepsWon']),
    losses: _count(json['losses']),
    matches: _count(json['matches']),
    declined: {
      for (final id in json['declined']! as List<Object?>) id! as String,
    },
  );

  static int _count(Object? json) => switch (json) {
    final int count when count >= 0 => count,
    _ => throw FormatException('Not a count: $json'),
  };

  /// Steps that are done. The next one is open, and the done ones can be played
  /// again. A number is enough: when a path gets another step in between, the
  /// player finds it among the done ones.
  final int stepsWon;

  /// Matches lost in a row on the open step.
  final int losses;

  /// Finished matches of this path. Gives each match its own name.
  final int matches;

  /// The [LearningUpgrade.id]s that the player does not want.
  final Set<String> declined;

  /// Encodes this progress to JSON.
  Map<String, Object?> toJson() => {
    'stepsWon': stepsWon,
    'losses': losses,
    'matches': matches,
    'declined': declined.toList(),
  };

  /// The one of this and [other] that is further along, or this one, with a
  /// number of matches that neither has used for a match. If it is [other], the
  /// upgrades that were declined here stay declined.
  PathProgress joined(PathProgress other) => other.stepsWon > stepsWon
      ? other.copyWith(
          matches: max(matches, other.matches),
          declined: {...declined, ...other.declined},
        )
      : copyWith(matches: max(matches, other.matches));

  /// A copy with other values.
  PathProgress copyWith({
    int? stepsWon,
    int? losses,
    int? matches,
    Set<String>? declined,
  }) => PathProgress(
    stepsWon: stepsWon ?? this.stepsWon,
    losses: losses ?? this.losses,
    matches: matches ?? this.matches,
    declined: declined ?? this.declined,
  );
}

/// How far somebody is on all paths.
@immutable
class LearningProgress {
  /// Creates a [LearningProgress].
  LearningProgress({this.pathId, Map<String, PathProgress> paths = const {}})
    : _paths = Map.unmodifiable(paths);

  /// Decodes what [toJson] wrote.
  factory LearningProgress.fromJson(Map<String, Object?> json) =>
      LearningProgress(
        pathId: json['pathId'] as String?,
        paths: {
          for (final MapEntry(:key, :value)
              in (json['paths']! as Map<String, Object?>).entries)
            key: PathProgress.fromJson(value! as Map<String, Object?>),
        },
      );

  final Map<String, PathProgress> _paths;

  /// The path that the player is on, or `null` before the first choice.
  final String? pathId;

  /// The progress on the path [pathId].
  PathProgress operator [](String pathId) => _paths[pathId] ?? PathProgress();

  /// Whether the player has played on the path [pathId].
  bool hasStarted(String pathId) => _paths.containsKey(pathId);

  /// Whether nothing was played or chosen yet.
  bool get isEmpty => pathId == null && _paths.isEmpty;

  /// Steps that are done, on all paths together.
  int get stepsWon => _paths.values.fold(0, (sum, path) => sum + path.stepsWon);

  /// The paths of this and of [other], each with [PathProgress.joined], on the
  /// path of this one.
  LearningProgress joined(LearningProgress other) => LearningProgress(
    pathId: pathId ?? other.pathId,
    paths: {
      ..._paths,
      for (final MapEntry(:key, :value) in other._paths.entries)
        key: _paths[key]?.joined(value) ?? value,
    },
  );

  /// Encodes this progress to JSON.
  Map<String, Object?> toJson() => {
    'pathId': pathId,
    'paths': {
      for (final MapEntry(:key, :value) in _paths.entries) key: value.toJson(),
    },
  };

  /// The player goes on with the path [pathId].
  LearningProgress choose(String pathId) =>
      LearningProgress(pathId: pathId, paths: _paths);

  /// [progress] on the path [pathId].
  LearningProgress withPath(String pathId, PathProgress progress) =>
      LearningProgress(
        pathId: this.pathId,
        paths: {..._paths, pathId: progress},
      );

  /// The match [matchName] has ended. One that is not the next match of its
  /// path changes nothing, so a result never counts twice.
  LearningProgress withResult(String matchName, {required bool won}) {
    final [pathId, stepText, matchText] = switch (matchName.split('/')) {
      [final path, final step, final match, ...] => [path, step, match],
      _ => throw ArgumentError.value(matchName, 'matchName', 'Not a match.'),
    };
    final step = int.parse(stepText);
    final path = this[pathId];
    if (int.parse(matchText) != path.matches) {
      return this;
    }
    final isOpenStep = step == path.stepsWon;
    return withPath(
      pathId,
      path.copyWith(
        matches: path.matches + 1,
        stepsWon: isOpenStep && won ? step + 1 : null,
        losses: isOpenStep ? (won ? 0 : path.losses + 1) : null,
      ),
    );
  }
}

/// A match of a [LearningCourse], ready to be played.
typedef LearningMatch = ({
  String name,
  DeckList deck,
  DeckList opponentDeck,
  BotDifficulty difficulty,
  int extraCards,
  LessonHelp help,
});

/// All paths that can be learned with a catalog.
class LearningCourse {
  /// Plans those of [paths] that have no problem with [catalog].
  /// If two packs have a path with the same ID, the first one counts.
  LearningCourse(CardCatalog catalog, Iterable<LearningPath> paths)
    : _catalog = catalog,
      plans = List.unmodifiable(_plansOf(catalog, paths));

  static Iterable<LearningPlan> _plansOf(
    CardCatalog catalog,
    Iterable<LearningPath> paths,
  ) {
    final plans = <String, LearningPlan>{};
    for (final path in paths) {
      if (!plans.containsKey(path.id) && path.problems(catalog).isEmpty) {
        plans[path.id] = LearningPlan(path, catalog);
      }
    }
    return plans.values;
  }

  final CardCatalog _catalog;

  /// The plan of each path, in the order of choosing.
  final List<LearningPlan> plans;

  /// The plan with [pathId], or `null` if these cards don't have it.
  LearningPlan? planOf(String? pathId) =>
      plans.where((plan) => plan.path.id == pathId).firstOrNull;

  /// Who plays against [plan] at step [index]: its rival, or the other paths
  /// take turns.
  LearningPlan opponentOf(LearningPlan plan, int index) {
    final upgrade = index - plan.growingSteps;
    if (upgrade >= 0 && plan.path.rivals.isNotEmpty) {
      if (planOf(plan.path.rivals[upgrade]) case final rival?) {
        return rival;
      }
    }
    if (plans.length == 1) {
      return plan;
    }
    final own = plans.indexOf(plan);
    return plans[(own + 1 + index % (plans.length - 1)) % plans.length];
  }

  DeckList _opponentDeck(LearningPlan plan, int index) =>
      opponentOf(plan, index).deckLike(plan, index);

  /// What the cards of the opponent at step [index] of [plan] do that neither
  /// the player's own cards nor an earlier opponent have shown.
  Set<LearningIdea> surprisesAt(LearningPlan plan, int index) {
    Set<LearningIdea> ideasOfOpponent(int step) => {
      for (final entry in _opponentDeck(plan, step).mainDeck)
        ...learningIdeasOf(_catalog.require(entry.cardId)),
    };
    return ideasOfOpponent(index).difference({
      for (final step in plan.steps.take(index + 1)) ...step.newIdeas,
      for (var step = 0; step < index; step++) ...ideasOfOpponent(step),
    });
  }

  /// The match of step [index] of [plan]. [hasHelp] gives the player
  /// [helpCards].
  LearningMatch matchOf(
    LearningPlan plan,
    int index,
    PathProgress progress, {
    bool hasHelp = false,
  }) => (
    name: [
      plan.path.id,
      index,
      progress.matches,
      // Another choice of cards is another match.
      for (final (i, step) in plan.steps.take(index + 1).indexed)
        if (progress.declined.contains(step.upgrade?.id)) i,
    ].join('/'),
    deck: plan.deckAt(index, declined: progress.declined),
    opponentDeck: _opponentDeck(plan, index),
    difficulty: plan.steps[index].difficulty,
    extraCards: hasHelp ? helpCards : 0,
    help: .at(index),
  );
}
