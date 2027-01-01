import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/training_cubit.dart';
import '../cubit/training_state.dart';
import '../findings/weak_spots.dart';
import 'cost_rows.dart';
import 'moment_row.dart';

/// Shows which moves and matchups cost the player the most, and the moments to
/// play again. Needs a [TrainingCubit] above it.
class TrainingScreen extends StatelessWidget {
  /// Creates the screen.
  const TrainingScreen({
    required this.catalog,
    required this.onOpen,
    required this.onBack,
    this.art,
    super.key,
  });

  /// Knows the cards and the words of the game.
  final CardCatalog catalog;

  /// Opens the moment at an index of the list that is shown.
  final void Function(List<Moment> moments, int index) onOpen;

  /// Leaves the screen.
  final VoidCallback onBack;

  /// Draws the pictures of the Leaders. Without it, they are in simple shapes.
  final LeaderArtBuilder? art;

  /// A card of a pack that is not open any more only has its number.
  String _leader(String id) => catalog[id]?.nameWithId ?? id;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<TrainingCubit>().state;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const .fromLTRB(4, 4, 16, 0),
          child: Row(
            children: [
              named(
                'corsair_training_back',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: 'Back',
                  onPressed: onBack,
                  icon: const Icon(RealmIcons.arrowLeft),
                ),
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Your Weak Spots', style: context.texts.heading),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final isWide = constraints.maxWidth >= 1000 * scale;
              return SingleChildScrollView(
                key: const ValueKey('corsair_training_scroll'),
                padding: const .fromLTRB(16, 8, 16, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1500),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      spacing: 16,
                      children: [
                        _Progress(state: state),
                        if (state.reviewed > 0)
                          ..._findings(context, state, isWide: isWide),
                        if (state.played > 0)
                          Text(
                            _about,
                            key: const ValueKey('corsair_training_about'),
                            style: context.texts.small,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  static const _about =
      'This is what the strongest bot thinks. It guesses the hidden cards and '
      'can be wrong, so take its moves as ideas. Only matches against the bot '
      'on this device count, and only the last ones can be played again. What '
      'the bot found stays here until you sign out.';

  List<Widget> _findings(
    BuildContext context,
    TrainingState state, {
    required bool isWide,
  }) {
    final cubit = context.read<TrainingCubit>();
    final TrainingState(:spots, :filter, :moments) = state;
    final words = catalog.words;
    final most = spots.habits.firstOrNull?.wins ?? 1;
    final habits = LongListCard(
      name: 'corsair_training_habits',
      icon: RealmIcons.crosshair,
      title: 'Moves that cost the most',
      hint: spots.habits.isEmpty
          ? null
          : 'The chances to win that you gave away, added up, with at most one '
                'win for each match. Tap one to see only its moments.',
      limit: 6,
      rows: [
        for (final cost in spots.habits)
          HabitRow(
            key: ValueKey('corsair_training_habit_${cost.habit.name}'),
            cost: cost,
            most: most,
            words: words,
            isChosen: filter.habit == cost.habit,
            onPressed: () => cubit.choose((habit: cost.habit, leaderId: null)),
          ),
        if (spots.habits.isEmpty)
          Padding(
            padding: const .symmetric(horizontal: 16),
            child: Text(
              'The bot found nothing clearly better in '
              '${counted(state.decisions, 'decision')}. Well played!',
              key: const ValueKey('corsair_training_nothing'),
              style: context.texts.body,
            ),
          ),
      ],
    );
    final matchups = LongListCard(
      name: 'corsair_training_matchups',
      icon: RealmIcons.sword,
      title: 'Matchups that cost the most',
      hint: spots.matchups.isEmpty
          ? null
          : '${words.leaders} against whom you lost more often than in your '
                'other matches.',
      limit: 5,
      rows: [
        for (final cost in spots.matchups)
          MatchupRow(
            key: ValueKey('corsair_training_matchup_${cost.leaderId}'),
            cost: cost,
            leader: catalog[cost.leaderId],
            name: _leader(cost.leaderId),
            art: art,
            isChosen: filter.leaderId == cost.leaderId,
            onPressed: () =>
                cubit.choose((habit: null, leaderId: cost.leaderId)),
          ),
        if (spots.matchups.isEmpty)
          Padding(
            padding: const .symmetric(horizontal: 16),
            child: Text(
              'You do about as well against every ${words.leader} so far.',
              key: const ValueKey('corsair_training_even'),
              style: context.texts.body,
            ),
          ),
      ],
    );
    final solved = moments.where((moment) => moment.isSolved).length;
    final list = LongListCard(
      // A long list is closed again for another filter.
      key: ValueKey(('corsair_training_moments', filter)),
      name: 'corsair_training_moments',
      icon: RealmIcons.refresh,
      title: switch (filter) {
        (:final habit?, leaderId: _) =>
          'Moments to play again: ${habit.title(words)}',
        (habit: _, :final leaderId?) =>
          'Moments to play again: ${_leader(leaderId)}',
        _ => 'Moments to play again',
      },
      action: moments.isEmpty
          ? null
          : NamedButton(
              name: 'corsair_training_start',
              kind: RealmButton.new,
              onPressed: () => onOpen(moments, 0),
              icon: RealmIcons.play,
              label: 'Start Training',
            ),
      hint: [
        if (moments.isEmpty && filter == everyMoment)
          'There is none. The bot found nothing clearly better in your matches.'
        else if (moments.isEmpty)
          'There is none here. Against this ${words.leader}, the bot found '
              'nothing clearly better, or your matches are too old.'
        else ...[
          'How likely a win was after your move, and with the best one.',
          'What the bot would do shows once you solve a moment.',
        ],
        if (solved > 0) '$solved of ${moments.length} solved.',
      ].join(' '),
      rows: [
        for (final (i, moment) in moments.indexed)
          MomentRow(
            key: ValueKey('corsair_training_moment_${moment.name}'),
            moment: moment,
            leader: catalog[moment.opponentId],
            opponent: _leader(moment.opponentId),
            words: words,
            art: art,
            onPressed: () => onOpen(moments, i),
          ),
      ],
      footer: filter == everyMoment
          ? null
          : NamedButton(
              name: 'corsair_training_all_moments',
              kind: RealmButton.quiet,
              onPressed: () => cubit.choose(everyMoment),
              icon: RealmIcons.arrowLeft,
              label: 'All moments',
            ),
    );
    return isWide
        ? [
            Row(
              crossAxisAlignment: .start,
              spacing: 16,
              children: [
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: .stretch,
                    spacing: 16,
                    children: [habits, matchups],
                  ),
                ),
                Expanded(flex: 5, child: list),
              ],
            ),
          ]
        : [habits, matchups, list];
  }
}

/// How many matches this is about, and whether there is more to come.
class const _Progress({required final TrainingState state})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final TrainingState(
      :played,
      :reviewed,
      :waiting,
      :changed,
      :failed,
      :isWorking,
    ) = state;
    if (played == 0) {
      return isWorking
          ? const Center(
              child: RealmSpinner(semanticsLabel: 'Looking for your matches'),
            )
          : Text(
              'There is no finished match against the bot on this device yet. '
              'Play some, and see here what to practise.',
              key: const ValueKey('corsair_training_empty'),
              style: texts.body,
            );
    }
    final total = reviewed + waiting;
    final seen =
        '${counted(reviewed, 'match', 'matches')} and '
        '${counted(state.decisions, 'decision')}';
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 6,
      children: [
        if (isWorking) ...[
          Text(
            'The bot looks at your matches: $reviewed of $total done. You can '
            'already use what is here.',
            key: const ValueKey('corsair_training_working'),
            style: texts.label,
          ),
          RealmProgressBar(
            value: total == 0 ? null : reviewed / total,
            semanticsLabel: 'Looking at your matches',
          ),
        ] else
          Text(
            [
              'The bot looked at $seen.',
              if (reviewed > 0 && reviewed < _fewMatches)
                'These are few, so much of this can be luck.',
            ].join(' '),
            key: const ValueKey('corsair_training_done'),
            style: texts.label,
          ),
        if (changed > 0)
          Text(
            '${changed == 1 ? '1 other match is' : '$changed other matches '
                      'are'} left out, because the cards or rules have changed '
            'since.',
            key: const ValueKey('corsair_training_changed'),
            style: texts.small,
          ),
        if (failed > 0)
          Text(
            '${counted(failed, 'match', 'matches')} could not be looked at '
            'because of a mistake in the app.',
            key: const ValueKey('corsair_training_failed'),
            style: texts.small,
          ),
      ],
    );
  }

  static const _fewMatches = 10;
}
