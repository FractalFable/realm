import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/arena_cubit.dart';
import '../cubit/arena_state.dart';
import 'arena_parts.dart';
import 'arena_run_page.dart';
import 'arena_stage_views.dart';

/// The arena against bots: the choice of a Leader, the draft, the trades between
/// matches, and the result. The matches themselves happen on the table of the
/// app.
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

  /// Opens the arena against people. Without it, there is none.
  final VoidCallback? onOpenOnline,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocBuilder<ArenaCubit, ArenaState>(
    builder: (context, state) {
      final cubit = context.read<ArenaCubit>();
      return Column(
        crossAxisAlignment: .stretch,
        children: [
          if (onOpenOnline case final onOpenOnline?)
            ArenaSwitch(isOnline: false, onSwitch: onOpenOnline),
          Expanded(
            child: switch (state) {
              ArenaUnavailable() => const ArenaNotice(
                name: 'corsair_arena_unavailable',
                text: 'There are too few cards for a draft.',
              ),
              final ArenaUnderway state => ArenaRunPage(
                game: cubit,
                view: cubit.viewOf(state),
                cardBuilder: cardBuilder,
                smallCardBuilder: smallCardBuilder,
                onSaveDeck: onSaveDeck,
                warning: state.isSaved
                    ? null
                    : const RealmTag(
                        key: ValueKey('corsair_arena_not_saved'),
                        tone: .bad,
                        icon: Icon(RealmIcons.warning),
                        child: Text(
                          'This device has no room to keep your run. It is lost '
                          'when you close the page.',
                        ),
                      ),
                matchBuilder: (_) => ArenaMatchView(
                  run: state.run,
                  match: cubit.match!,
                  leader: cubit.engine.catalog.require(
                    cubit.match!.opponentDeck.leaderId,
                  ),
                  isOpen: cubit.match!.id == unfinishedMatch,
                  cardBuilder: cardBuilder,
                  onPlay: onPlay,
                ),
              ),
            },
          ),
        ],
      );
    },
  );
}
