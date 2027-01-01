import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/results_cubit.dart';
import '../cubit/results_state.dart';
import 'results_filter.dart';
import 'results_parts.dart';
import 'results_summary.dart';

/// Shows how often the player won with each deck, against each Leader, and with
/// the first or second turn. Needs a [ResultsCubit] above it.
class ResultsScreen extends StatefulWidget {
  /// Creates the screen.
  const ResultsScreen({
    required this.catalog,
    required this.onBack,
    this.onTrain,
    this.art,
    super.key,
  });

  /// Knows the names of the Leaders.
  final CardCatalog catalog;

  /// Draws the pictures of the Leaders. Without it, they are in simple shapes.
  final LeaderArtBuilder? art;

  /// Leaves the screen.
  final VoidCallback onBack;

  /// Shows what cost the player the most, or `null` if nothing can.
  final VoidCallback? onTrain;

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  ResultFilter _filter = everyMatch;

  /// The only deck that counts, or `null` for all.
  PlayedDeck? _deck;

  /// A card of a pack that is not open any more only has its number.
  String _leader(String id) => widget.catalog[id]?.nameWithId ?? id;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ResultsCubit>().state;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const .fromLTRB(4, 4, 16, 0),
          child: Row(
            children: [
              Semantics(
                identifier: 'corsair_results_back',
                child: RealmIconButton(
                  key: const ValueKey('corsair_results_back'),
                  tooltip: 'Back to the lobby',
                  onPressed: widget.onBack,
                  icon: const Icon(RealmIcons.arrowLeft),
                ),
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Your Win Rates', style: context.texts.heading),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              return SingleChildScrollView(
                key: const ValueKey('corsair_results_scroll'),
                padding: const .fromLTRB(16, 8, 16, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1400),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      spacing: 16,
                      children: [
                        ..._notices(state),
                        if (state.results.isNotEmpty)
                          ..._numbers(
                            state.results,
                            isWide: constraints.maxWidth >= 800 * scale,
                          ),
                        Text(
                          _whatCounts(state),
                          key: const ValueKey('corsair_results_what_counts'),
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

  /// What the player has to know before the numbers.
  List<Widget> _notices(ResultsState state) => [
    if (state is ResultsIncomplete)
      RealmCard(
        key: const ValueKey('corsair_results_incomplete'),
        padding: const .all(16),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 8,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                'Your online matches are missing here. ${state.message}',
                style: context.texts.body,
              ),
            ),
            NamedButton(
              name: 'corsair_results_retry',
              kind: RealmButton.soft,
              onPressed: () => unawaited(context.read<ResultsCubit>().retry()),
              icon: RealmIcons.arrowCounterClockwise,
              label: 'Try Again',
            ),
          ],
        ),
      ),
    if (state is ResultsLoading)
      const Center(
        child: SizedBox.square(
          dimension: 24,
          child: RealmSpinner(
            key: ValueKey('corsair_results_loading'),
            semanticsLabel: 'Loading your online matches',
          ),
        ),
      ),
    if (state is ResultsReady && state.results.isEmpty)
      Text(
        'There is no finished match yet. Play one against the bot or online, '
        'and see here how your decks do.',
        key: const ValueKey('corsair_results_empty'),
        style: context.texts.body,
      ),
  ];

  static const _counts =
      'Every match that was played to its end counts, also if somebody gave '
      'up. Practice, replays, the Learning Path, Voyages, and the Arena do '
      'not count.';
  static const _where =
      'Matches against the bot are only known on the device where you played '
      'them, until you sign out.';
  static const _limit =
      'Only your last ${PlayedResult.maxCount} matches against people and your '
      'last ${PlayedResult.maxCount} against the bot count.';

  static String _whatCounts(ResultsState state) => [
    _counts,
    _where,
    if (state is ResultsReady && !state.isSignedIn)
      'Sign in to see your online matches, too.',
    if (state.results.length >= PlayedResult.maxCount) _limit,
  ].join(' ');

  List<Widget> _numbers(List<PlayedResult> results, {required bool isWide}) {
    final filters = filtersFor(results);
    // The matches that made up the chosen ones can be gone after a load.
    final filter = filters.firstWhere(
      (filter) => filter.name == _filter.name,
      orElse: () => everyMatch,
    );
    final fitting = results.where(filter.fits).toList();
    final decks = talliesByDeck(fitting);
    final deck = decks.any((entry) => entry.$1 == _deck) ? _deck : null;
    final shown = deck == null
        ? fitting
        : fitting.where((result) => playedDeckOf(result) == deck).toList();
    final total = ResultTally(shown);

    final deckSection = ResultSection(
      name: 'corsair_results_deck',
      icon: RealmIcons.cards,
      art: widget.art,
      title: deck == null ? 'With each deck' : 'With this deck',
      hint: deck == null && decks.length > 1
          ? 'Tap a deck to see only its matches.'
          : null,
      rows: [
        for (final (played, tally) in decks)
          if (deck == null || played == deck)
            ResultRow(
              name: '${played.leaderId}_${played.name}',
              title: played.name,
              leader: widget.catalog[played.leaderId],
              subtitle: _leader(played.leaderId),
              tally: tally,
              onPressed: deck == null && decks.length > 1
                  ? () => setState(() => _deck = played)
                  : null,
            ),
      ],
      footer: deck == null
          ? null
          : NamedButton(
              name: 'corsair_results_all_decks',
              kind: RealmButton.quiet,
              onPressed: () => setState(() => _deck = null),
              icon: RealmIcons.arrowLeft,
              label: 'All decks',
            ),
    );
    final opponentSection = ResultSection(
      // A long list is closed again for another deck.
      key: ValueKey(('corsair_results_opponents', deck)),
      name: 'corsair_results_opponent',
      icon: RealmIcons.crosshair,
      art: widget.art,
      title: deck == null
          ? 'Against each ${widget.catalog.words.leader}'
          : '${deck.name} against each ${widget.catalog.words.leader}',
      rows: [
        for (final (leaderId, tally) in talliesByOpponent(shown))
          ResultRow(
            name: leaderId,
            title: _leader(leaderId),
            leader: widget.catalog[leaderId],
            tally: tally,
          ),
      ],
    );
    final onTrain = results.any((result) => result.isAgainstBot)
        ? widget.onTrain
        : null;
    return [
      if (filters.length > 1 || onTrain != null)
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: .center,
          children: [
            if (filters.length > 1)
              ResultFilterChip(
                filters: filters,
                selected: filter,
                onChanged: (filter) => setState(() {
                  _filter = filter;
                  // Or it would come back by itself with the next filter.
                  if (!results.any(
                    (r) => filter.fits(r) && playedDeckOf(r) == _deck,
                  )) {
                    _deck = null;
                  }
                }),
              ),
            if (onTrain != null)
              NamedButton(
                name: 'corsair_results_train',
                kind: RealmButton.soft,
                onPressed: onTrain,
                icon: RealmIcons.crosshair,
                label: 'Your Weak Spots',
              ),
          ],
        ),
      ResultSummary(
        title: deck?.name ?? 'All decks',
        tally: total,
        // That of the deck that was played the most, if all count.
        leader: switch (deck ?? decks.firstOrNull?.$1) {
          final shown? => widget.catalog[shown.leaderId],
          null => null,
        },
        art: widget.art,
        isWide: isWide,
      ),
      if (isWide)
        Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            Expanded(child: deckSection),
            Expanded(child: opponentSection),
          ],
        )
      else ...[
        deckSection,
        opponentSection,
      ],
    ];
  }
}
