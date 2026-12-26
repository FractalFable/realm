import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../repositories/learning_store.dart';
import 'learning_state.dart';

/// Leads a new player through the steps of a path.
class LearningCubit extends Cubit<LearningState> {
  /// Creates a [LearningCubit] for the paths of [course], which goes on where
  /// the player stopped.
  LearningCubit({required this.course, required LearningStore store})
    : _store = store,
      super(_stateOf(course, store.load()));

  /// What can be learned with the current cards.
  final LearningCourse course;

  final LearningStore _store;

  static LearningState _stateOf(
    LearningCourse course,
    LearningProgress progress, {
    int? stepIndex,
    LearningNews? news,
    bool isSaved = true,
  }) {
    if (course.plans.isEmpty) {
      return const LearningUnavailable();
    }
    final plan = course.planOf(progress.pathId);
    if (plan == null) {
      return LearningChoosing(progress);
    }
    final path = progress[plan.path.id];
    final open = path.stepsWon.clamp(0, plan.steps.length - 1);
    return LearningOnPath(
      plan: plan,
      progress: path,
      stepIndex: stepIndex == null || stepIndex > open ? open : stepIndex,
      news: news,
      isSaved: isSaved,
    );
  }

  /// Starts from what the device has now, because another tab can have changed
  /// it. If the device had no room, what this tab knows is newer.
  LearningProgress get _latest => _unsaved ?? _store.load();
  LearningProgress? _unsaved;

  void _change(
    LearningProgress progress, {
    int? stepIndex,
    LearningNews? news,
  }) {
    final isSaved = _store.save(progress);
    _unsaved = isSaved ? null : progress;
    emit(
      _stateOf(
        course,
        progress,
        stepIndex: stepIndex,
        news: news,
        isSaved: isSaved,
      ),
    );
  }

  /// Goes on with the path [pathId], or starts it.
  void choosePath(String pathId) => _change(_latest.choose(pathId));

  /// Lets the player choose another path. This one keeps its progress.
  void leavePath() => emit(LearningChoosing(_latest));

  /// Shows step [index], if it is open.
  void showStep(int index) {
    if (state case LearningOnPath(:final plan, :final openStep)
        when index <= openStep) {
      // The other tab can be on another path.
      emit(_stateOf(course, _latest.choose(plan.path.id), stepIndex: index));
    }
  }

  /// Takes the upgrade of the step on the screen, or keeps the old cards.
  void setUpgrade({required bool isTaken}) {
    if (state case LearningOnPath(
      :final plan,
      :final stepIndex,
      step: LearningStep(:final upgrade?),
    )) {
      final latest = _latest.choose(plan.path.id);
      final path = latest[plan.path.id];
      _change(
        latest.withPath(
          plan.path.id,
          path.copyWith(
            declined: isTaken
                ? path.declined.difference({upgrade.id})
                : {...path.declined, upgrade.id},
          ),
        ),
        stepIndex: stepIndex,
      );
    }
  }

  /// The match of the step on the screen, or `null` without one.
  LearningMatch? match({bool hasHelp = false}) => switch (state) {
    LearningOnPath(:final plan, :final stepIndex, :final progress) =>
      course.matchOf(plan, stepIndex, progress, hasHelp: hasHelp),
    LearningChoosing() || LearningUnavailable() => null,
  };

  /// The match [name], one of [match], has ended.
  void matchEnded(String name, {required bool won}) {
    final before = _latest;
    final after = before.withResult(name, won: won);
    if (identical(before, after)) {
      return;
    }
    final [pathId, stepText, ...] = name.split('/');
    final step = int.parse(stepText);
    final opened = after[pathId].stepsWon > before[pathId].stepsWon;
    final plan = course.planOf(pathId);
    _change(
      after.choose(pathId),
      stepIndex: opened ? null : step,
      news: !won
          ? .lost
          : !opened
          ? null
          : after[pathId].stepsWon >= (plan?.steps.length ?? 0)
          ? .finished
          : .won,
    );
  }
}
