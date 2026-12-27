import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// What the learning screen shows.
@immutable
sealed class LearningState {
  const LearningState();
}

/// These cards have no path to learn with.
final class LearningUnavailable extends LearningState {
  /// Creates a [LearningUnavailable].
  const LearningUnavailable();
}

/// The player chooses what to learn with.
final class LearningChoosing extends LearningState {
  /// Creates a [LearningChoosing].
  const LearningChoosing(this.progress);

  /// How far they are on each path.
  final LearningProgress progress;
}

/// How the last match went, right after it.
enum LearningNews {
  /// A new step is open.
  won,

  /// The step can be played again.
  lost,

  /// The last step is done, too.
  finished,
}

/// The player is on a path and looks at one of its steps.
final class LearningOnPath extends LearningState {
  /// Creates a [LearningOnPath].
  const LearningOnPath({
    required this.plan,
    required this.progress,
    required this.stepIndex,
    this.news,
    this.isSaved = true,
  });

  /// The path with its steps.
  final LearningPlan plan;

  /// How far the player is on it.
  final PathProgress progress;

  /// Which step is on the screen.
  final int stepIndex;

  /// What just happened, if the player comes from a match.
  final LearningNews? news;

  /// Whether the device had room for the progress.
  final bool isSaved;

  /// The step on the screen.
  LearningStep get step => plan.steps[stepIndex];

  /// The furthest step that the player can play.
  int get openStep => progress.stepsWon < plan.steps.length
      ? progress.stepsWon
      : plan.steps.length - 1;

  /// Whether the upgrade of the step on the screen is in the deck.
  bool get hasUpgrade => !progress.declined.contains(step.upgrade?.id);

  /// Whether every step is done.
  bool get isFinished => progress.stepsWon >= plan.steps.length;

  /// Whether the step on the screen is done.
  bool get isStepWon => stepIndex < progress.stepsWon;

  /// Whether the step on the screen went wrong so often that help is offered.
  bool get offersHelp =>
      !isStepWon &&
      stepIndex == progress.stepsWon &&
      progress.losses >= lossesBeforeHelp;

  /// The player's deck with everything unlocked so far.
  DeckList get deck => plan.deckAt(openStep, declined: progress.declined);

  /// Whether [deck] is complete, so that it can be played anywhere.
  bool get isDeckComplete => openStep >= plan.growingSteps - 1;
}
