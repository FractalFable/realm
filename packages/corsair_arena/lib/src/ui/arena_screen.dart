import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/arena_cubit.dart';
import '../cubit/arena_state.dart';
import 'arena_dialogs.dart';
import 'arena_parts.dart';
import 'arena_stage_views.dart';

/// The arena: the choice of a Leader, the draft, the trades between matches, and
/// the result. The matches themselves happen on the table of the app.
class const ArenaScreen({
  /// Draws a card.
  required final ArenaCardBuilder cardBuilder,

  /// Draws a card so small that only its picture and its numbers matter.
  required final ArenaCardBuilder smallCardBuilder,

  /// Opens the table for a match.
  required final void Function(ArenaMatch match) onPlay,

  /// Puts the deck of a run into the decks of the player.
  required final Future<bool> Function(DeckList deck) onSaveDeck,

  /// The ID of the match that the player has left in the middle, if any.
  final String? unfinishedMatch,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocBuilder<ArenaCubit, ArenaState>(
    builder: (context, state) {
      final cubit = context.read<ArenaCubit>();
      return switch (state) {
        ArenaUnavailable() => const Center(
          child: Padding(
            padding: .all(24),
            child: Text(
              'There are too few cards for a draft.',
              key: ValueKey('corsair_arena_unavailable'),
              textAlign: .center,
            ),
          ),
        ),
        final ArenaUnderway state => Column(
          crossAxisAlignment: .stretch,
          children: [
            if (state.run.leaderId != null)
              _Status(cubit: cubit, run: state.run, cardBuilder: cardBuilder),
            if (!state.isSaved)
              const Padding(
                padding: .fromLTRB(16, 8, 16, 0),
                child: RealmTag(
                  key: ValueKey('corsair_arena_not_saved'),
                  tone: .bad,
                  icon: Icon(RealmIcons.warning),
                  child: Text(
                    'This device has no room to keep your run. It is lost when '
                    'you close the page.',
                  ),
                ),
              ),
            Expanded(child: _page(cubit, state)),
          ],
        ),
      };
    },
  );

  Widget _page(ArenaCubit cubit, ArenaUnderway state) {
    final run = state.run;
    final engine = cubit.engine;
    final stage = engine.stageOf(run);
    return SingleChildScrollView(
      // At the top again for each stage, but not for each card.
      key: ValueKey('corsair_arena_${stage.name}'),
      padding: const .all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: switch (stage) {
              .match => 860,
              .leader || .over => cardPageWidth,
              .draft || .trade => 1520,
            },
          ),
          child: RealmSelectionArea(
            child: switch (stage) {
              .leader => ArenaLeaderView(
                cubit: cubit,
                state: state,
                cardBuilder: cardBuilder,
              ),
              .draft || .trade => ArenaOfferView(
                cubit: cubit,
                run: run,
                // Such a run always has room for another card.
                offer: engine.offerIn(run)!,
                cardBuilder: cardBuilder,
                smallCardBuilder: smallCardBuilder,
              ),
              .match => ArenaMatchView(
                run: run,
                match: cubit.match!,
                leader: engine.catalog.require(
                  cubit.match!.opponentDeck.leaderId,
                ),
                isOpen: cubit.match!.id == unfinishedMatch,
                cardBuilder: cardBuilder,
                onPlay: onPlay,
              ),
              .over => ArenaOverView(
                cubit: cubit,
                state: state,
                cardBuilder: cardBuilder,
                onSaveDeck: onSaveDeck,
              ),
            },
          ),
        ),
      ),
    );
  }
}

/// The wins, the losses, and the ways to the deck and to the end of the run,
/// above every page.
class const _Status({
  required final ArenaCubit cubit,
  required final ArenaRun run,
  required final ArenaCardBuilder cardBuilder,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.colors.line)),
    ),
    child: Padding(
      padding: const .fromLTRB(16, 4, 8, 4),
      child: Wrap(
        alignment: .spaceBetween,
        crossAxisAlignment: .center,
        spacing: 12,
        children: [
          Row(
            mainAxisSize: .min,
            spacing: 16,
            children: [
              Semantics(
                container: true,
                label: '${run.wins} of $maxArenaWins wins',
                excludeSemantics: true,
                child: Row(
                  mainAxisSize: .min,
                  spacing: 4,
                  children: [
                    Icon(
                      RealmIcons.trophy,
                      size: 22,
                      color: context.colors.ember,
                    ),
                    Text(
                      '${run.wins} / $maxArenaWins',
                      key: const ValueKey('corsair_arena_wins'),
                      style: context.texts.label,
                    ),
                  ],
                ),
              ),
              Semantics(
                container: true,
                label: '${run.losses} of $maxArenaLosses losses',
                child: Row(
                  mainAxisSize: .min,
                  children: [
                    for (var loss = maxArenaLosses; loss >= 1; loss--)
                      Icon(
                        loss > run.losses
                            ? RealmIcons.heart
                            : RealmIcons.heartBreak,
                        size: 22,
                        color: loss > run.losses
                            ? context.colors.danger
                            : context.colors.lineStrong,
                      ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: .min,
            children: [
              if (!run.isOver)
                Semantics(
                  identifier: 'corsair_arena_end',
                  child: RealmIconButton(
                    key: const ValueKey('corsair_arena_end'),
                    tooltip: 'End Run',
                    icon: const Icon(RealmIcons.flagPennant),
                    onPressed: () => askToRetire(context, cubit).ignore(),
                  ),
                ),
              ArenaButton(
                name: 'corsair_arena_deck',
                label: 'Deck (${run.deckSize})',
                icon: RealmIcons.cards,
                kind: RealmButton.quiet,
                onPressed: () => unawaited(
                  showArenaDeck(
                    context,
                    engine: cubit.engine,
                    run: run,
                    cardBuilder: cardBuilder,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
