import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/arena_cubit.dart';
import 'arena_parts.dart';

/// Shows the whole deck of [run].
Future<void> showArenaDeck(
  BuildContext context, {
  required ArenaEngine engine,
  required ArenaRun run,
  required ArenaCardBuilder cardBuilder,
}) => showRealmPage<void>(
  context: context,
  canDismiss: true,
  builder: (_) => ArenaPage(
    title: 'Your deck: ${counted(run.deckSize, 'card')}',
    backName: 'corsair_arena_deck_back',
    children: [
      ArenaGrid(
        children: [
          ArenaCard(
            picture: cardBuilder(engine.catalog.require(run.leaderId!)),
            captions: ['Your ${engine.catalog.words.leader}'],
          ),
          for (final (card, count) in deckRows(engine.catalog, run.deck))
            ArenaCard(
              picture: cardBuilder(card),
              tier: engine.tierOf(run, card.id),
              captions: [counted(count, 'copy', 'copies')],
            ),
        ],
      ),
    ],
  ),
);

/// Lets the player choose which card of the deck of [run] leaves for [takes].
Future<void> chooseWhatLeaves(
  BuildContext context, {
  required ArenaCubit cubit,
  required ArenaRun run,
  required CardDefinition takes,
  required ArenaCardBuilder cardBuilder,
}) => showRealmPage<void>(
  context: context,
  canDismiss: true,
  builder: (context) {
    final engine = cubit.engine;
    int copies(CardDefinition card) =>
        engine.copiesToTrade(run, takes: takes.id, gives: card.id);
    return ArenaPage(
      title: 'What leaves your deck?',
      backName: 'corsair_arena_trade_back',
      children: [
        Text(
          '${takes.nameWithId} takes its place, with as many copies as leave.',
        ),
        Appearing(
          child: ArenaGrid(
            children: [
              for (final (card, count) in deckRows(engine.catalog, run.deck))
                if (copies(card) > 0)
                  ArenaCard(
                    picture: cardBuilder(card),
                    tier: engine.tierOf(run, card.id),
                    captions: ['You have ${counted(count, 'copy', 'copies')}'],
                    button: ArenaButton(
                      name: 'corsair_arena_give_${card.id}',
                      label: 'Replace ${copies(card)}',
                      semanticsLabel:
                          'Replace ${counted(copies(card), 'copy', 'copies')} '
                          'of ${card.nameWithId}',
                      kind: RealmButton.soft,
                      onPressed: () {
                        cubit.act(
                          // Only for the offer that the player has seen.
                          (now) => now.steps == run.steps
                              ? engine.trade(
                                  now,
                                  takes: takes.id,
                                  gives: card.id,
                                )
                              : now,
                        );
                        Navigator.pop(context);
                      },
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  },
);

/// Ends the run of [cubit] early, if the player is sure.
Future<void> askToRetire(BuildContext context, ArenaCubit cubit) async {
  final isSure = await showRealmDialog<bool>(
    context: context,
    builder: (context) => RealmDialog(
      title: const Text('End this run?'),
      content: const Text(
        'You play no more matches with this deck here. You can still save it to '
        'your decks once it is complete.',
      ),
      actions: [
        ArenaButton(
          name: 'corsair_arena_keep_going',
          label: 'Keep Going',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.pop(context, false),
        ),
        ArenaButton(
          name: 'corsair_arena_confirm_end',
          label: 'End Run',
          kind: RealmButton.danger,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
  if (isSure ?? false) {
    cubit.act(cubit.engine.retire);
  }
}
