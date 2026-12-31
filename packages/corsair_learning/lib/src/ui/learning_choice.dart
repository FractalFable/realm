import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'learning_parts.dart';
import 'learning_texts.dart';

/// Lets the player choose which deck to learn with.
class LearningChoice extends StatelessWidget {
  /// Creates a [LearningChoice].
  const LearningChoice({
    required this.course,
    required this.progress,
    required this.onChoose,
    required this.cardBuilder,
    super.key,
  });

  /// What there is to choose from.
  final LearningCourse course;

  /// How far the player is on each path.
  final LearningProgress progress;

  /// Gets the ID of the chosen path.
  final ValueChanged<String> onChoose;

  /// Draws the Leaders.
  final LearningCardBuilder cardBuilder;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      const LearningSection(
        icon: RealmIcons.compass,
        title: 'Learn the game step by step',
        children: [
          Text(
            'Choose a Leader that you like. You start with a small deck of '
            'simple cards. Each step shows you one new thing and a few new '
            'cards, and then you play a match with them. In the end you have '
            'a complete deck, and you know every card in it.',
          ),
          Text(
            'You cannot choose wrong: you can start with another one at any '
            'time and keep what you have.',
          ),
        ],
      ),
      for (final plan in course.plans)
        _Path(
          key: ValueKey(plan.path.id),
          plan: plan,
          stepsWon: progress[plan.path.id].stepsWon,
          hasStarted: progress.hasStarted(plan.path.id),
          onChoose: () => onChoose(plan.path.id),
          cardBuilder: cardBuilder,
        ),
    ],
  );
}

class _Path extends StatelessWidget {
  const _Path({
    required this.plan,
    required this.stepsWon,
    required this.hasStarted,
    required this.onChoose,
    required this.cardBuilder,
    super.key,
  });

  final LearningPlan plan;
  final int stepsWon;
  final bool hasStarted;
  final VoidCallback onChoose;
  final LearningCardBuilder cardBuilder;

  @override
  Widget build(BuildContext context) {
    final steps = plan.steps.length;
    final colors = colorsOf(plan.leader);
    return RealmCard(
      padding: const .all(16),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 16,
        children: [
          SizedBox(
            width: 132,
            child: SelectionContainer.disabled(child: cardBuilder(plan.leader)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              spacing: 8,
              children: [
                Semantics(
                  header: true,
                  child: Text(colors, style: context.texts.name),
                ),
                if (plan.path.summary.isNotEmpty) Text(plan.path.summary),
                Text(
                  !hasStarted
                      ? '$steps steps'
                      : stepsWon >= steps
                      ? 'All $steps steps done'
                      : '$stepsWon of $steps steps done',
                  style: context.texts.small,
                ),
                NamedButton(
                  name: 'corsair_learning_choose_${plan.path.id}',
                  label: hasStarted ? 'Go on' : 'Start with $colors',
                  icon: RealmIcons.play,
                  kind: hasStarted ? RealmButton.new : RealmButton.soft,
                  onPressed: onChoose,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
