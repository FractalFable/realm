import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/arena_cubit.dart';
import '../cubit/arena_state.dart';
import 'arena_dialogs.dart';
import 'arena_parts.dart';

class const _Title(final String text) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: Text(text, style: context.texts.title));
}

/// Explains the arena and lets the player choose a Leader.
class const ArenaLeaderView({
  required final ArenaCubit cubit,
  required final ArenaUnderway state,
  required final ArenaCardBuilder cardBuilder,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ArenaCubit(:engine) = cubit;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        const _Title('Draft a deck for the arena'),
        Text(
          'Choose one of three cards again and again until you have a deck of '
          '${engine.deckSize}. Rare cards turn up on the way. Then play until '
          'you have won $maxArenaWins matches or lost $maxArenaLosses. After '
          'each match you can trade some of your cards for better ones, and '
          'your opponents get stronger with each win.',
        ),
        if (state.best case final best?)
          Text(
            'Your best run: ${counted(best, 'win')}',
            key: const ValueKey('corsair_arena_best'),
            style: context.texts.label,
          ),
        if (state.replacesRun)
          const RealmTag(
            key: ValueKey('corsair_arena_replaces'),
            tone: .attention,
            icon: Icon(RealmIcons.warning),
            child: Text(
              'Your last run needs cards that are not loaded now. A new one '
              'replaces it.',
            ),
          ),
        Semantics(
          header: true,
          child: Text(
            'Choose your ${engine.catalog.words.leader}',
            style: context.texts.name,
          ),
        ),
        Appearing(
          key: ValueKey(state.run.seed),
          child: ArenaGrid(
            isChoice: true,
            children: [
              for (final (index, leader)
                  in engine.leaderOffers(state.run).indexed)
                ArenaCard(
                  picture: cardBuilder(leader),
                  captions: [colorsText(leader)],
                  button: ArenaButton(
                    name: 'corsair_arena_leader_$index',
                    label: 'Choose',
                    semanticsLabel: 'Choose ${leader.nameWithId}',
                    kind: RealmButton.new,
                    onPressed: () =>
                        cubit.act((run) => engine.chooseLeader(run, leader.id)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Three cards to choose from, in the draft and after a match.
class const ArenaOfferView({
  required final ArenaCubit cubit,
  required final ArenaRun run,
  required final ArenaOffer offer,
  required final ArenaCardBuilder cardBuilder,

  /// Draws the cards of the deck.
  required final ArenaCardBuilder smallCardBuilder,
  super.key,
}) extends StatelessWidget {
  /// From here on, the deck is beside the cards.
  static const double _wide = 940;

  static const double _gap = 24;

  /// The most that a card on offer can be wide.
  static const double _widestOffer = 330;

  /// How wide the deck is beside the cards: it gets what they leave.
  static double _deckWidth(double room) =>
      (room - _gap - 3 * _widestOffer - 2 * ArenaGrid.gap).clamp(340, 480);

  void _take(BuildContext context, CardDefinition card) {
    final engine = cubit.engine;
    if (engine.stageOf(run) == .draft) {
      // Only from the offer that the player has seen.
      cubit.act(
        (now) => now.steps == run.steps ? engine.pick(now, card.id) : now,
      );
    } else {
      chooseWhatLeaves(
        context,
        cubit: cubit,
        run: run,
        takes: card,
        cardBuilder: cardBuilder,
      ).ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = cubit.engine;
    final isDraft = engine.stageOf(run) == .draft;
    final offers = Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        _Title(
          isDraft
              ? 'Choose a card'
              : run.wonLast
              ? 'You won! Improve your deck'
              : 'You lost. Improve your deck',
        ),
        if (isDraft)
          RealmProgressBar(
            value: run.deckSize / engine.deckSize,
            semanticsLabel: '${run.deckSize} of ${engine.deckSize} cards',
          )
        else
          Text(
            'Take one of these cards, and choose what leaves your deck for it. '
            '${run.trades == 1 ? 'This is the last offer before your next '
                      'match.' : 'There are ${run.trades} offers before your '
                      'next match.'}',
          ),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: .center,
          children: [
            if (isDraft)
              Text(
                '${run.deckSize} of ${engine.deckSize} cards',
                key: const ValueKey('corsair_arena_progress'),
                style: context.texts.label,
              ),
            if (offer.tier != .normal)
              RealmTag(
                key: const ValueKey('corsair_arena_rare_offer'),
                tone: .attention,
                icon: const Icon(RealmIcons.sparkle),
                child: Text('${tierText(offer.tier)} offer'),
              ),
          ],
        ),
        Appearing(
          key: ValueKey('${run.seed}/${run.steps}'),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: [
              ArenaGrid(
                isChoice: true,
                widest: _widestOffer,
                children: [
                  for (final (index, card) in offer.cards.indexed)
                    ArenaCard(
                      picture: cardBuilder(card),
                      tier: engine.tierOf(run, card.id),
                      captions: [
                        if (run.deck[card.id] case final count?)
                          'You have ${counted(count, 'copy', 'copies')}',
                      ],
                      button: ArenaButton(
                        name: 'corsair_arena_take_$index',
                        label: 'Take ${engine.copiesOf(run, card.id)}',
                        semanticsLabel:
                            'Take ${counted(engine.copiesOf(run, card.id), 'copy', 'copies')} of ${card.nameWithId}',
                        kind: RealmButton.new,
                        onPressed: () => _take(context, card),
                      ),
                    ),
                ],
              ),
              if (!isDraft)
                Center(
                  child: ArenaButton(
                    name: 'corsair_arena_skip',
                    label: 'Take None of Them',
                    kind: RealmButton.quiet,
                    onPressed: () => cubit.act(
                      (now) =>
                          now.steps == run.steps ? engine.skipTrade(now) : now,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final deck = DeckPanel(
      catalog: engine.catalog,
      leader: engine.catalog.require(run.leaderId!),
      deck: run.deck,
      size: engine.deckSize,
      cardBuilder: smallCardBuilder,
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < _wide
          ? Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [offers, deck],
            )
          : Row(
              crossAxisAlignment: .start,
              spacing: _gap,
              children: [
                Expanded(child: offers),
                SizedBox(width: _deckWidth(constraints.maxWidth), child: deck),
              ],
            ),
    );
  }
}

/// Introduces an opponent before a match.
class const ArenaMatchView({
  required final ArenaRun run,
  required final ArenaMatch match,

  /// The Leader of the opponent.
  required final CardDefinition leader,

  /// Whether the player has left this match in the middle.
  required final bool isOpen,
  required final ArenaCardBuilder cardBuilder,
  required final void Function(ArenaMatch match) onPlay,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final words = Column(
      crossAxisAlignment: .start,
      spacing: 12,
      children: [
        RealmTag(child: Text('Match ${run.wins + run.losses + 1}')),
        _Title(leader.nameWithId),
        Text(
          'Your opponent has drafted a deck, too'
          '${run.wins == 0 ? '' : ', and has won '
                    '${counted(run.wins, 'match', 'matches')} with it, like '
                    'you'}. '
          'They play ${switch (match.difficulty) {
            .novice => 'like a beginner',
            .standard => 'solidly',
            .tactical => 'well',
            .planning => 'very well, and plan ahead',
          }}.',
        ),
        Text(
          run.losses == maxArenaLosses - 1
              ? 'If you lose this one, your run is over.'
              : 'You can lose '
                    '${counted(maxArenaLosses - run.losses - 1, 'more match', 'more matches')} without ending your run.',
          style: context.texts.small,
        ),
        ArenaButton(
          name: 'corsair_arena_play',
          label: isOpen ? 'Continue Match' : 'Play',
          icon: RealmIcons.sword,
          kind: RealmButton.new,
          onPressed: () => onPlay(match),
        ),
      ],
    );
    return RealmCard(
      padding: const .all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 560;
          final card = SizedBox(
            width: isNarrow ? 240 : 300,
            child: SelectionContainer.disabled(child: cardBuilder(leader)),
          );
          return isNarrow
              ? Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  // The button first: a card with much text is tall.
                  children: [
                    words,
                    Center(child: card),
                  ],
                )
              : Row(
                  crossAxisAlignment: .start,
                  spacing: 20,
                  children: [
                    card,
                    Expanded(child: words),
                  ],
                );
        },
      ),
    );
  }
}

/// The result of a run, with what can become of its deck.
class const ArenaOverView({
  required final ArenaCubit cubit,
  required final ArenaUnderway state,
  required final ArenaCardBuilder cardBuilder,
  required final Future<bool> Function(DeckList deck) onSaveDeck,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final engine = cubit.engine;
    final run = state.run;
    final id = run.leaderId;
    final leader = id == null ? null : engine.catalog.require(id);
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        _Title(
          run.wins >= maxArenaWins
              ? 'You have won the arena!'
              : 'Your run is over',
        ),
        Text(
          '${counted(run.wins, 'win')} and '
          '${counted(run.losses, 'loss', 'losses')}. Your best run: '
          '${counted(state.best ?? run.wins, 'win')}.',
          key: const ValueKey('corsair_arena_result'),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ArenaButton(
              name: 'corsair_arena_again',
              label: 'New Run',
              icon: RealmIcons.play,
              kind: RealmButton.new,
              onPressed: cubit.startAgain,
            ),
            // An unfinished draft is no deck that anybody could play with.
            if (leader != null && run.deckSize >= engine.deckSize)
              _SaveButton(
                key: ValueKey(run.seed),
                onSave: () => onSaveDeck(
                  engine.deckOf(run, name: 'Arena: ${leader.nameWithId}'),
                ),
              ),
          ],
        ),
        if (leader != null)
          ArenaGrid(
            children: [
              ArenaCard(
                picture: cardBuilder(leader),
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
    );
  }
}

/// Saves the deck once, however often it is tapped.
class const _SaveButton({
  /// Returns whether it worked.
  required final Future<bool> Function() onSave,
  super.key,
}) extends StatefulWidget {
  @override
  State<_SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<_SaveButton> {
  bool _isBusy = false;
  bool _isSaved = false;

  Future<void> _save() async {
    setState(() => _isBusy = true);
    var isSaved = false;
    try {
      isSaved = await widget.onSave();
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _isSaved = isSaved;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ArenaButton(
    name: 'corsair_arena_save_deck',
    label: _isSaved ? 'Saved to My Decks' : 'Save to My Decks',
    icon: RealmIcons.save,
    onPressed: _isBusy || _isSaved ? null : () => unawaited(_save()),
  );
}
