import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/meta_cubit.dart';
import '../cubit/meta_state.dart';
import 'meta_improvements.dart';
import 'meta_labels.dart';
import 'meta_results.dart';

/// Chooses the decks of a meta, lets them play each other and improve, and
/// shows the matchups. A wide screen has what runs on the left, and the decks
/// with their results on the right.
class MetaScreen extends StatefulWidget {
  const MetaScreen({super.key});

  @override
  State<MetaScreen> createState() => _MetaScreenState();
}

class _MetaScreenState extends State<MetaScreen> {
  // What is chosen there stays when a window gets one column more or less.
  final _improvementsKey = GlobalKey();
  final _resultsKey = GlobalKey();

  /// Less width than this has room for one column only.
  static const double _wide = 900;

  @override
  Widget build(BuildContext context) => CardMentionPage(
    child: BlocBuilder<MetaCubit, MetaState>(
      builder: (context, state) {
        final cubit = context.read<MetaCubit>();
        final simulation = _Simulation(cubit: cubit, state: state);
        final improvements = MetaImprovements(
          key: _improvementsKey,
          cubit: cubit,
          state: state,
        );
        final decks = _Decks(cubit: cubit, state: state);
        final results = switch (state.report) {
          final report? => MetaResults(
            key: _resultsKey,
            report: report,
            catalog: cubit.catalog,
          ),
          null => null,
        };
        return LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final isWide = constraints.maxWidth >= _wide * scale;
            return SingleChildScrollView(
              key: const ValueKey('corsair_meta_screen'),
              padding: const .all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isWide ? 1800 : 760),
                  child: RealmSelectionArea(
                    child: isWide
                        ? Row(
                            crossAxisAlignment: .start,
                            spacing: 16,
                            children: [
                              SizedBox(
                                width: 480 * scale,
                                child: _column([simulation, improvements]),
                              ),
                              Expanded(child: _column([decks, ?results])),
                            ],
                          )
                        // The decks are last, because there can be many, and
                        // those chosen at the start fit.
                        : _column([simulation, ?results, improvements, decks]),
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );

  static Widget _column(List<Widget> children) =>
      Column(crossAxisAlignment: .stretch, spacing: 16, children: children);
}

class _Decks extends StatelessWidget {
  const _Decks({required this.cubit, required this.state});

  final MetaCubit cubit;
  final MetaState state;

  @override
  Widget build(BuildContext context) => TitledCard(
    icon: RealmIcons.cards,
    title: 'Decks in the meta',
    hint:
        'Choose at least two. A deck with share 3 is met three times as '
        'often as one with share 1.',
    children: [
      if (state.decks.isEmpty)
        const Text('No playable decks yet. Build one under Decks.'),
      MetaGrid(
        minWidth: 270,
        // So that a share is clearly that of the deck before it.
        gap: 32,
        children: [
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
                        cubit.catalog
                            .require(candidate.deck.leaderId)
                            .nameWithId,
                      ),
                      value: candidate.isIncluded,
                      onChanged: state.isRunning
                          ? null
                          : (value) => cubit.setIncluded(
                              candidate.id,
                              isIncluded: value,
                            ),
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
    return TitledCard(
      icon: RealmIcons.chartBar,
      title: 'Simulation',
      hint:
          'The computer plays ${state.included.length} of your decks against '
          'each other, and each deck goes first in half of its matches. '
          'More matches give more exact numbers. Strong players plan their '
          'turns, which takes several times as long.',
      children: [
        MetaGrid(
          minWidth: 200,
          children: [
            _Setting(
              label: 'Matches for each pair',
              child: RealmSegments<int>(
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
            ),
            _Setting(
              label: 'Players',
              child: RealmSegments<MetaPlayers>(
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
            ),
          ],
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
          NamedButton(
            name: 'corsair_meta_simulate',
            label: 'Simulate',
            icon: RealmIcons.play,
            kind: RealmButton.new,
            onPressed: state.canRun ? () => unawaited(cubit.simulate()) : null,
          ),
        if (!state.isRunning && state.included.length < 2)
          Text('Choose at least two decks.', style: context.texts.small),
      ],
    );
  }
}

/// A choice with its name above it.
class _Setting extends StatelessWidget {
  const _Setting({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 8,
    children: [
      Text(label, style: context.texts.label),
      child,
    ],
  );
}
