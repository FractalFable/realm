import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/meta_cubit.dart';
import '../cubit/meta_state.dart';
import 'meta_improvements.dart';
import 'meta_labels.dart';
import 'meta_results.dart';

/// Chooses the decks of a meta, lets them play each other and improve, and
/// shows the matchups.
class MetaScreen extends StatelessWidget {
  const MetaScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocBuilder<MetaCubit, MetaState>(
    builder: (context, state) {
      final cubit = context.read<MetaCubit>();
      final sections = [
        _Simulation(cubit: cubit, state: state),
        if (state.report case final report?)
          MetaResults(report: report, catalog: cubit.catalog),
        MetaImprovements(cubit: cubit, state: state),
        // Last, because it can be long and the decks chosen at the start fit.
        _Decks(cubit: cubit, state: state),
      ];
      return SingleChildScrollView(
        key: const ValueKey('corsair_meta_screen'),
        padding: const .all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: RealmSelectionArea(
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: sections,
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Decks extends StatelessWidget {
  const _Decks({required this.cubit, required this.state});

  final MetaCubit cubit;
  final MetaState state;

  @override
  Widget build(BuildContext context) => MetaSection(
    icon: RealmIcons.cards,
    title: 'Decks in the meta',
    hint:
        'Choose at least two. A deck with share 3 is met three times as '
        'often as one with share 1.',
    children: [
      if (state.decks.isEmpty)
        const Text('No playable decks yet. Build one under Decks.'),
      for (final candidate in state.decks)
        Row(
          key: ValueKey(candidate.id),
          spacing: 8,
          children: [
            Expanded(
              child: Semantics(
                identifier: 'corsair_meta_include_${candidate.id}',
                child: RealmCheckTile(
                  key: ValueKey('corsair_meta_include_${candidate.id}'),
                  padding: .zero,
                  title: Text(candidate.deck.name),
                  subtitle: Text(
                    cubit.catalog.require(candidate.deck.leaderId).nameWithId,
                  ),
                  value: candidate.isIncluded,
                  onChanged: state.isRunning
                      ? null
                      : (value) =>
                            cubit.setIncluded(candidate.id, isIncluded: value),
                ),
              ),
            ),
            if (candidate.isIncluded)
              _Weight(
                candidate: candidate,
                onChanged: state.isRunning
                    ? null
                    : (weight) => cubit.setWeight(candidate.id, weight),
              ),
          ],
        ),
    ],
  );
}

class _Weight extends StatelessWidget {
  const _Weight({required this.candidate, required this.onChanged});

  final MetaCandidate candidate;
  final ValueChanged<int>? onChanged;

  Future<void> _choose(BuildContext context) async {
    final choice = await showRealmMenu(
      context: context,
      selected: candidate.weight,
      options: [
        for (var weight = 1; weight <= MetaCandidate.maxWeight; weight++)
          RealmOption(value: weight, child: Text('Share $weight')),
      ],
    );
    if (choice != null && context.mounted) {
      onChanged?.call(choice.value);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_meta_weight_${candidate.id}',
    child: RealmChip.action(
      key: ValueKey('corsair_meta_weight_${candidate.id}'),
      tooltip: 'How common ${candidate.deck.name} is',
      onPressed: onChanged == null ? null : () => unawaited(_choose(context)),
      child: Text('Share ${candidate.weight}'),
    ),
  );
}

class _Simulation extends StatelessWidget {
  const _Simulation({required this.cubit, required this.state});

  final MetaCubit cubit;
  final MetaState state;

  @override
  Widget build(BuildContext context) {
    final job = state.job;
    return MetaSection(
      icon: RealmIcons.chartBar,
      title: 'Simulation',
      hint:
          'The computer plays ${state.included.length} of your decks against '
          'each other, and each deck goes first in half of its matches. '
          'Choose the decks at the end of this page.',
      children: [
        Text(
          'Matches for each pair of decks. More give more exact numbers.',
          style: context.texts.label,
        ),
        RealmSegments<int>(
          segments: [
            for (final games in const [50, 200, 1000])
              RealmSegment(
                value: games,
                key: ValueKey('corsair_meta_games_$games'),
                identifier: 'corsair_meta_games_$games',
                child: Text('$games'),
              ),
          ],
          selected: state.gamesPerMatchup,
          onSelected: state.isRunning ? null : cubit.setGamesPerMatchup,
        ),
        Text(
          'How well both sides play. Strong players plan their turns, which '
          'takes several times as long.',
          style: context.texts.label,
        ),
        RealmSegments<MetaPlayers>(
          segments: [
            for (final players in MetaPlayers.values)
              RealmSegment(
                value: players,
                key: ValueKey('corsair_meta_players_${players.name}'),
                identifier: 'corsair_meta_players_${players.name}',
                child: Text(players.label),
              ),
          ],
          selected: state.players,
          onSelected: state.isRunning ? null : cubit.setPlayers,
        ),
        if (state.hasFailed)
          Semantics(
            liveRegion: true,
            child: Text(
              'The run broke off, because the computer cannot play one of the '
              'cards. Leave out a deck and try again.',
              style: TextStyle(color: context.colors.danger),
            ),
          ),
        if (job is MetaSimulating)
          MetaProgress(
            text: '${job.gamesPlayed} of ${job.totalGames} matches played',
            job: job,
            onStop: cubit.stop,
          )
        else
          MetaButton(
            name: 'corsair_meta_simulate',
            label: 'Simulate',
            icon: RealmIcons.play,
            isMain: true,
            onPressed: state.canRun ? () => unawaited(cubit.simulate()) : null,
          ),
        if (!state.isRunning && state.included.length < 2)
          Text('Choose at least two decks.', style: context.texts.small),
      ],
    );
  }
}
