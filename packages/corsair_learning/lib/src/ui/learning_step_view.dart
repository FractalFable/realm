import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/learning_state.dart';
import 'learning_parts.dart';
import 'learning_texts.dart';

/// One step: what is new, which cards come with it, and the match.
class LearningStepView extends StatefulWidget {
  /// Creates a [LearningStepView].
  const LearningStepView({
    required this.state,
    required this.course,
    required this.catalog,
    required this.cardBuilder,
    required this.onSetUpgrade,
    required this.onPlay,
    required this.canContinue,
    required this.endsAnother,
    super.key,
  });

  /// The path and the step.
  final LearningOnPath state;

  /// Knows who the opponent is.
  final LearningCourse course;

  /// Has the names of the cards.
  final CardCatalog catalog;

  /// Draws the new cards.
  final LearningCardBuilder cardBuilder;

  /// Takes an upgrade, or leaves it.
  final ValueChanged<bool> onSetUpgrade;

  /// Starts the match, or goes on with it.
  final void Function({required bool hasHelp}) onPlay;

  /// Whether the match of this step has begun.
  final bool canContinue;

  /// Whether a match of this step takes the place of another unfinished one.
  final bool endsAnother;

  @override
  State<LearningStepView> createState() => _LearningStepViewState();
}

class _LearningStepViewState extends State<LearningStepView> {
  bool _hasHelp = false;

  @override
  Widget build(BuildContext context) {
    final LearningStepView(:state, :course, :catalog) = widget;
    final step = state.step;
    final plan = state.plan;
    final resource = catalog.manifest.resourceLabel;
    final opponent = course.opponentOf(plan, state.stepIndex);
    final surprises = course.surprisesAt(plan, state.stepIndex);
    final copies = {
      for (final entry
          in plan
              .deckAt(state.stepIndex, declined: state.progress.declined)
              .mainDeck)
        entry.cardId: entry.count,
    };
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        LearningSection(
          icon: RealmIcons.robot,
          title: 'Your teacher',
          children: [
            Text(teacherText(.at(state.stepIndex))),
            Text(
              'Turn it off and on with the robot at the table, or in the menu '
              'there on a phone.',
              style: context.texts.small,
            ),
            // Who wants to play now needs to read nothing before.
            if (state.stepIndex == 0 && !state.isStepWon)
              NamedButton(
                name: 'corsair_learning_play_now',
                label: widget.canContinue
                    ? 'Continue the match'
                    : 'Start right away',
                icon: RealmIcons.play,
                kind: RealmButton.new,
                onPressed: () =>
                    widget.onPlay(hasHelp: _hasHelp && state.offersHelp),
              ),
          ],
        ),
        LearningSection(
          icon: RealmIcons.bookOpen,
          title:
              'Step ${state.stepIndex + 1}: '
              '${stepTitle(plan, state.stepIndex, resource: resource)}',
          children: [
            if (step.newIdeas.isEmpty)
              const Text(
                'Nothing new to learn here, only new cards of a kind that you '
                'already know.',
              ),
            for (final idea in step.newIdeas)
              _Idea(idea: idea, resource: resource, words: catalog.words),
          ],
        ),
        LearningSection(
          icon: RealmIcons.cards,
          title: state.stepIndex == 0
              ? 'Your first cards'
              : step.newCards.length == 1
              ? 'New card'
              : 'New cards',
          children: [
            LearningCards(
              cards: step.newCards,
              cardBuilder: widget.cardBuilder,
              captionOf: (card) => [
                switch (copies[card.id]) {
                  final count? => '$count in your deck.',
                  null => 'Not in your deck.',
                },
                ?plan.path.notes[card.id],
              ].join(' '),
            ),
            Text('Tap a card to read all of it.', style: context.texts.small),
            if (step.upgrade case final upgrade?) ...[
              TextWithCardNames([
                (text: 'They take the place of ', card: null),
                for (final (index, entry) in upgrade.replaces.indexed) ...[
                  (
                    text: '${index > 0 ? ' and ' : ''}${entry.count} × ',
                    card: null,
                  ),
                  (
                    text: catalog.require(entry.cardId).nameWithId,
                    card: catalog.require(entry.cardId),
                  ),
                ],
                (text: '.', card: null),
              ]),
              Semantics(
                identifier: 'corsair_learning_upgrade',
                child: RealmSwitchTile(
                  key: const ValueKey('corsair_learning_upgrade'),
                  padding: .zero,
                  title: const Text('Use the new cards'),
                  subtitle: const Text(
                    'You can change this before each match.',
                  ),
                  value: state.hasUpgrade,
                  onChanged: widget.onSetUpgrade,
                ),
              ),
            ],
          ],
        ),
        LearningSection(
          icon: RealmIcons.sword,
          title: 'Your opponent',
          children: [
            TextWithCardNames([
              (text: opponent.leader.nameWithId, card: opponent.leader),
              (
                text:
                    ', ${colorsOf(opponent.leader)}, '
                    '${opponentLevel(step.difficulty)}'
                    // Later on, it plays the deck of a rival.
                    '${step.upgrade == null ? ' and knows as much as you' : ''}'
                    '.',
                card: null,
              ),
            ]),
            if (surprises.isNotEmpty) ...[
              Text('Watch out for this:', style: context.texts.label),
              for (final idea in surprises)
                _Idea(idea: idea, resource: resource, words: catalog.words),
            ],
            if (state.offersHelp && !widget.canContinue)
              Semantics(
                identifier: 'corsair_learning_help',
                child: RealmSwitchTile(
                  key: const ValueKey('corsair_learning_help'),
                  padding: .zero,
                  title: const Text('Start with $helpCards more cards'),
                  subtitle: const Text(
                    'This one is hard. A little help is fine.',
                  ),
                  value: _hasHelp,
                  onChanged: (value) => setState(() => _hasHelp = value),
                ),
              ),
            if (widget.endsAnother)
              Text(
                'You have another match that is not over. It ends without a '
                'result when you start this one.',
                key: const ValueKey('corsair_learning_ends_another'),
                style: context.texts.small,
              ),
            NamedButton(
              name: 'corsair_learning_play',
              label: widget.canContinue
                  ? 'Continue the match'
                  : state.isStepWon
                  ? 'Play it again'
                  : 'Play the match',
              icon: RealmIcons.play,
              kind: RealmButton.new,
              onPressed: () =>
                  widget.onPlay(hasHelp: _hasHelp && state.offersHelp),
            ),
          ],
        ),
      ],
    );
  }
}

class _Idea extends StatelessWidget {
  const _Idea({
    required this.idea,
    required this.resource,
    required this.words,
  });

  final LearningIdea idea;
  final String resource;
  final GameWords words;

  @override
  Widget build(BuildContext context) {
    final (:title, :text) = ideaText(idea, resource: resource, words: words);
    return Column(
      key: ValueKey('corsair_learning_idea_${idea.name}'),
      crossAxisAlignment: .stretch,
      spacing: 2,
      children: [
        Text(title, style: context.texts.label),
        Text(text),
      ],
    );
  }
}
