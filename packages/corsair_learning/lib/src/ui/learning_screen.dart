import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/learning_cubit.dart';
import '../cubit/learning_state.dart';
import 'learning_choice.dart';
import 'learning_parts.dart';
import 'learning_step_view.dart';
import 'learning_texts.dart';

export 'learning_parts.dart' show LearningCardBuilder;

/// Teaches the game with real matches: choose a deck, learn one thing at a
/// time, unlock cards, and play.
///
/// Expects a [LearningCubit] above it.
class LearningScreen extends StatelessWidget {
  /// Creates a [LearningScreen].
  const LearningScreen({
    required this.catalog,
    required this.cardBuilder,
    required this.onPlay,
    required this.onSaveDeck,
    super.key,
    this.unfinishedMatch,
  });

  /// The cards of the course.
  final CardCatalog catalog;

  /// Draws a card, and opens it when it is tapped.
  final LearningCardBuilder cardBuilder;

  /// Opens the table with this match, or goes on with it if it has begun.
  final ValueChanged<LearningMatch> onPlay;

  /// Puts a complete deck into the player's decks.
  final ValueChanged<DeckList> onSaveDeck;

  /// Name of the match that the device kept, if it can go on.
  final String? unfinishedMatch;

  @override
  Widget build(BuildContext context) => CardMentionPage(
    child: BlocBuilder<LearningCubit, LearningState>(
      builder: (context, state) {
        final cubit = context.read<LearningCubit>();
        return SingleChildScrollView(
          // Another step starts at its top.
          key: switch (state) {
            LearningOnPath(:final plan, :final stepIndex) => ValueKey(
              'corsair_learning_${plan.path.id}_$stepIndex',
            ),
            LearningChoosing() ||
            LearningUnavailable() => const ValueKey('corsair_learning_choice'),
          },
          padding: const .all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: RealmSelectionArea(
                child: switch (state) {
                  LearningUnavailable() => const Text(
                    'These cards have no learning path.',
                  ),
                  LearningChoosing(:final progress) => LearningChoice(
                    course: cubit.course,
                    progress: progress,
                    onChoose: cubit.choosePath,
                    cardBuilder: cardBuilder,
                  ),
                  LearningOnPath() => _onPath(cubit, state),
                },
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _onPath(LearningCubit cubit, LearningOnPath state) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      _Overview(state: state, onLeave: cubit.leavePath),
      if (state.news case final news?) _News(news: news),
      LearningStepView(
        state: state,
        course: cubit.course,
        catalog: catalog,
        cardBuilder: cardBuilder,
        canContinue:
            unfinishedMatch != null && unfinishedMatch == cubit.match()?.name,
        endsAnother:
            unfinishedMatch != null && unfinishedMatch != cubit.match()?.name,
        onSetUpgrade: (isTaken) => cubit.setUpgrade(isTaken: isTaken),
        onPlay: ({required hasHelp}) {
          if (cubit.match(hasHelp: hasHelp) case final match?) {
            onPlay(match);
          }
        },
      ),
      _Deck(
        state: state,
        catalog: catalog,
        onSave: () => onSaveDeck(state.deck),
      ),
      _Steps(
        state: state,
        resource: catalog.manifest.resourceLabel,
        onShow: cubit.showStep,
      ),
    ],
  );
}

/// Which path this is, and how far the player is.
class _Overview extends StatelessWidget {
  const _Overview({required this.state, required this.onLeave});

  final LearningOnPath state;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final steps = state.plan.steps.length;
    final won = state.isFinished ? steps : state.progress.stepsWon;
    return LearningSection(
      icon: RealmIcons.compass,
      title: '${state.plan.leader.nameWithId}, ${colorsOf(state.plan.leader)}',
      children: [
        Text(
          state.isFinished
              ? 'All $steps steps done. You know this deck now.'
              : '$won of $steps steps done',
        ),
        RealmProgressBar(value: won / steps, semanticsLabel: 'Steps done'),
        if (!state.isSaved)
          Semantics(
            liveRegion: true,
            child: Text(
              'This device has no room to keep your progress. It is lost when '
              'you close the app.',
              style: TextStyle(color: context.colors.danger),
            ),
          ),
        NamedButton(
          name: 'corsair_learning_leave',
          label: 'Learn with another Leader',
          icon: RealmIcons.arrowsLeftRight,
          kind: RealmButton.quiet,
          onPressed: onLeave,
        ),
      ],
    );
  }
}

/// How the last match went.
class _News extends StatelessWidget {
  const _News({required this.news});

  final LearningNews news;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: LearningSection(
      icon: news == .lost ? RealmIcons.heart : RealmIcons.trophy,
      title: switch (news) {
        .won => 'You won! Here is the next step.',
        .lost => 'Not this time',
        .finished => 'You finished the path!',
      },
      children: [
        Text(switch (news) {
          .won => 'New cards are in your deck. Look at them before you play.',
          .lost =>
            'You lose nothing. The cards come in another order next time, so '
                'just try again.',
          .finished =>
            'Save the deck below to use it in any match, or learn with '
                'another Leader.',
        }),
      ],
    ),
  );
}

/// What the player's deck is made of now.
class _Deck extends StatelessWidget {
  const _Deck({
    required this.state,
    required this.catalog,
    required this.onSave,
  });

  final LearningOnPath state;
  final CardCatalog catalog;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final deck = state.deck;
    return LearningSection(
      icon: RealmIcons.package,
      title: 'Your deck: ${deck.mainDeckCount} cards',
      children: [
        for (final entry in deck.mainDeck)
          CardMention(
            key: ValueKey('corsair_learning_deck_${entry.cardId}'),
            card: catalog.require(entry.cardId),
            child: Row(
              crossAxisAlignment: .start,
              spacing: 12,
              children: [
                Text('${entry.count} ×', style: context.texts.label),
                Expanded(child: Text(catalog.require(entry.cardId).nameWithId)),
              ],
            ),
          ),
        if (state.isDeckComplete)
          NamedButton(
            name: 'corsair_learning_save_deck',
            label: 'Save to my decks',
            icon: RealmIcons.save,
            onPressed: onSave,
          )
        else
          Text(
            'The deck is complete after step ${state.plan.growingSteps - 1}. '
            'Then you can save it and use it in any match.',
            style: context.texts.small,
          ),
      ],
    );
  }
}

/// All steps. Those that are done can be opened again.
class _Steps extends StatelessWidget {
  const _Steps({
    required this.state,
    required this.resource,
    required this.onShow,
  });

  final LearningOnPath state;
  final String resource;
  final ValueChanged<int> onShow;

  @override
  Widget build(BuildContext context) => LearningSection(
    icon: RealmIcons.listChecks,
    title: 'All steps',
    children: [
      for (var index = 0; index < state.plan.steps.length; index++)
        Semantics(
          identifier: 'corsair_learning_step_$index',
          child: RealmTile(
            key: ValueKey('corsair_learning_step_$index'),
            padding: .zero,
            leading: Icon(
              index < state.progress.stepsWon
                  ? RealmIcons.checkCircle
                  : index <= state.openStep
                  ? RealmIcons.play
                  : RealmIcons.lock,
              semanticLabel: index < state.progress.stepsWon
                  ? 'Done'
                  : index <= state.openStep
                  ? 'Open'
                  : 'Locked',
            ),
            title: Text(
              '${index + 1}. ${stepTitle(state.plan, index, resource: resource)}',
            ),
            subtitle: Text(stepSummary(state.plan, index, resource: resource)),
            selected: index == state.stepIndex,
            isEnabled: index <= state.openStep,
            onPressed: index <= state.openStep ? () => onShow(index) : null,
          ),
        ),
    ],
  );
}
