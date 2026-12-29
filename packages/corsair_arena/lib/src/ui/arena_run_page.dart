import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/arena_game.dart';
import 'arena_dialogs.dart';
import 'arena_parts.dart';
import 'arena_stage_views.dart';

/// Whatever comes next in a run, with its wins and losses above it.
class const ArenaRunPage({
  required final ArenaGame game,
  required final ArenaView view,
  required final ArenaCardBuilder cardBuilder,

  /// Draws a card of the deck beside an offer.
  required final ArenaCardBuilder smallCardBuilder,

  /// Puts the deck of a run into the decks of the player.
  required final Future<bool> Function(DeckList deck) onSaveDeck,

  /// Builds the page before a match.
  required final WidgetBuilder matchBuilder,

  /// Whether the player can end the run now.
  final bool canEnd = true,

  /// What the player has to know on every page.
  final Widget? warning,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ArenaView(:run) = view;
    final stage = game.engine.stageOf(run);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (run.leaderId != null)
          _Status(
            game: game,
            view: view,
            cardBuilder: cardBuilder,
            canEnd: canEnd,
          ),
        if (warning case final warning?)
          Padding(padding: const .fromLTRB(16, 8, 16, 0), child: warning),
        Expanded(
          child: SingleChildScrollView(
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
                      game: game,
                      view: view,
                      cardBuilder: cardBuilder,
                    ),
                    .draft || .trade => ArenaOfferView(
                      game: game,
                      view: view,
                      cardBuilder: cardBuilder,
                      smallCardBuilder: smallCardBuilder,
                    ),
                    .match => matchBuilder(context),
                    .over => ArenaOverView(
                      game: game,
                      view: view,
                      cardBuilder: cardBuilder,
                      onSaveDeck: onSaveDeck,
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Goes from the arena against bots to the one against people, and back.
class const ArenaSwitch({
  required final bool isOnline,
  required final VoidCallback onSwitch,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const .fromLTRB(16, 8, 16, 0),
    child: Center(
      child: Semantics(
        container: true,
        label: 'Opponents in the arena',
        child: RealmSegments<bool>(
          segments: const [
            RealmSegment(
              key: ValueKey('corsair_arena_bots'),
              identifier: 'corsair_arena_bots',
              value: false,
              icon: Icon(RealmIcons.robot),
              child: Text('Bots'),
            ),
            RealmSegment(
              key: ValueKey('corsair_arena_people'),
              identifier: 'corsair_arena_people',
              value: true,
              icon: Icon(RealmIcons.usersThree),
              child: Text('People'),
            ),
          ],
          selected: isOnline,
          onSelected: (_) => onSwitch(),
        ),
      ),
    ),
  );
}

/// A page of the arena with nothing but a [text], and what to do about it.
class const ArenaNotice({
  /// Key of the text.
  required final String name,
  required final String text,
  final Widget? button,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const .all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(text, key: ValueKey(name), textAlign: .center),
            ?button,
          ],
        ),
      ),
    ),
  );
}

/// The wins, the losses, and the ways to the deck and to the end of the run,
/// above every page.
class const _Status({
  required final ArenaGame game,
  required final ArenaView view,
  required final ArenaCardBuilder cardBuilder,
  required final bool canEnd,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ArenaView(:run) = view;
    return DecoratedBox(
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
                if (!run.isOver && canEnd)
                  Semantics(
                    identifier: 'corsair_arena_end',
                    child: RealmIconButton(
                      key: const ValueKey('corsair_arena_end'),
                      tooltip: 'End Run',
                      icon: const Icon(RealmIcons.flagPennant),
                      onPressed: view.isBusy
                          ? null
                          : () => askToRetire(
                              context,
                              game: game,
                              view: view,
                            ).ignore(),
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
                      engine: game.engine,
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
}
