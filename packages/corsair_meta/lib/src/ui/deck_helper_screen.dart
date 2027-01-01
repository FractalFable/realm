import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_helper_cubit.dart';
import '../cubit/deck_helper_state.dart';
import 'helper_advice.dart';
import 'helper_cards.dart';
import 'helper_setup.dart';

/// From this width on, the deck and what to do with it are side by side.
const double _wide = 1000;

/// Shows a deck, lets the player say what makes it special, and finds the cards
/// that win more with that idea.
///
/// Expects a [DeckHelperCubit] above it, which the app has given a deck.
class DeckHelperScreen extends StatelessWidget {
  const DeckHelperScreen({
    required this.art,
    required this.onOpenCard,
    required this.onBack,
    super.key,
  });

  /// Draws the picture of a card.
  final HelperCardArt art;

  /// Shows all of a card.
  final void Function(CardDefinition card) onOpenCard;

  /// Leads back to the deck builder.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => CardMentionPage(
    child: Column(
      key: const ValueKey('corsair_helper_screen'),
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const .fromLTRB(4, 4, 16, 4),
          child: Row(
            children: [
              Semantics(
                identifier: 'corsair_helper_back',
                child: RealmIconButton(
                  key: const ValueKey('corsair_helper_back'),
                  tooltip: 'Back to the decks',
                  onPressed: onBack,
                  icon: const Icon(RealmIcons.arrowLeft),
                ),
              ),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Deck Helper', style: context.texts.heading),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: BlocBuilder<DeckHelperCubit, DeckHelperState>(
            builder: (context, state) => switch (state.deck) {
              null => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const .all(16),
                    child: Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .stretch,
                      spacing: 16,
                      children: [
                        const Text(
                          'Open a deck under Decks, and ask for help there.',
                          textAlign: .center,
                        ),
                        HelperRandomButton(
                          cubit: context.read<DeckHelperCubit>(),
                          state: state,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              final deck => _body(context, state, deck),
            },
          ),
        ),
      ],
    ),
  );

  Widget _body(BuildContext context, DeckHelperState state, DeckList deck) {
    final cubit = context.read<DeckHelperCubit>();
    final deckView = _Deck(
      cubit: cubit,
      state: state,
      deck: deck,
      art: art,
      onOpenCard: onOpenCard,
    );
    final advice = switch (state.advice) {
      final advice? => HelperAdviceView(
        cubit: cubit,
        state: state,
        advice: advice,
        art: art,
        onOpenCard: onOpenCard,
      ),
      null => null,
    };
    final next = switch (state.next) {
      final next? => _Next(
        name: next.deck.name,
        current: deck.name,
        isRunning: state.isRunning,
        onOpen: cubit.openNext,
      ),
      null => null,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _wide) {
          return _scroll([
            ?next,
            HelperSetup(cubit: cubit, state: state),
            ?advice,
            deckView,
            HelperOpponents(cubit: cubit, state: state),
          ]);
        }
        return Row(
          crossAxisAlignment: .start,
          children: [
            Expanded(child: _scroll([?advice, deckView])),
            SizedBox(
              width: 480,
              child: _scroll([
                ?next,
                HelperSetup(cubit: cubit, state: state),
                HelperOpponents(cubit: cubit, state: state),
              ]),
            ),
          ],
        );
      },
    );
  }

  static Widget _scroll(List<Widget> children) => SingleChildScrollView(
    padding: const .fromLTRB(16, 8, 16, 24),
    child: RealmSelectionArea(
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: children,
      ),
    ),
  );
}

/// Another deck waits until the helper is done with this one.
class _Next extends StatelessWidget {
  const _Next({
    required this.name,
    required this.current,
    required this.isRunning,
    required this.onOpen,
  });

  final String name;
  final String current;
  final bool isRunning;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => TitledCard(
    icon: RealmIcons.hourglass,
    title: isRunning ? 'Still busy with $current' : 'Done with $current',
    children: [
      NamedButton(
        name: 'corsair_helper_next',
        label: isRunning ? 'Stop, and help with $name' : 'Help with $name',
        icon: RealmIcons.arrowRight,
        onPressed: onOpen,
      ),
    ],
  );
}

class _Deck extends StatelessWidget {
  const _Deck({
    required this.cubit,
    required this.state,
    required this.deck,
    required this.art,
    required this.onOpenCard,
  });

  final DeckHelperCubit cubit;
  final DeckHelperState state;
  final DeckList deck;
  final HelperCardArt art;
  final void Function(CardDefinition card) onOpenCard;

  @override
  Widget build(BuildContext context) {
    final catalog = cubit.catalog;
    final leader = catalog[deck.leaderId];
    final entries = [
      for (final entry in deck.mainDeck)
        if (catalog[entry.cardId] case final card?)
          (card: card, copies: entry.count),
    ]..sort((a, b) => (a.card.cost ?? 0).compareTo(b.card.cost ?? 0));
    return TitledCard(
      icon: RealmIcons.cards,
      title: deck.name.trim().isEmpty ? 'Unsaved deck' : deck.name,
      hint: state.isFromLeader
          ? 'The helper builds the whole deck. It tries several, most of them '
                'with cards from decks that people play, and improves the best.'
          : state.missingCards > 0
          ? 'This deck has ${deck.mainDeckCount} of the '
                '${deck.mainDeckCount + state.missingCards} cards that it '
                'needs. The helper adds '
                'the rest, and keeps the cards that you mark.'
          : 'Mark the cards that make this deck yours. The helper keeps all '
                'their copies, and looks for better ones in place of the '
                'others.',
      children: [
        HelperCardGrid(
          children: [
            if (leader != null)
              HelperCard(
                key: ValueKey('leader_${leader.id}'),
                card: leader,
                copies: catalog.words.leader,
                words: catalog.words,
                art: art,
                isMarked: true,
                onOpen: () => onOpenCard(leader),
              ),
            for (final (:card, :copies) in entries)
              HelperCard(
                key: ValueKey(card.id),
                card: card,
                copies: '$copies×',
                words: catalog.words,
                art: art,
                isMarked: state.keep.contains(card.baseCardId),
                onOpen: () => onOpenCard(card),
                action: _Keep(cubit: cubit, state: state, card: card),
              ),
          ],
        ),
      ],
    );
  }
}

class _Keep extends StatelessWidget {
  const _Keep({required this.cubit, required this.state, required this.card});

  final DeckHelperCubit cubit;
  final DeckHelperState state;
  final CardDefinition card;

  @override
  Widget build(BuildContext context) {
    final isKept = state.keep.contains(card.baseCardId);
    return Align(
      alignment: .centerLeft,
      child: Semantics(
        identifier: 'corsair_helper_keep_${card.id}',
        label: card.nameWithId,
        child: RealmChip(
          key: ValueKey('corsair_helper_keep_${card.id}'),
          selected: isKept,
          onSelected: state.isRunning
              ? null
              : (value) => cubit.setKept(card.id, isKept: value),
          child: const Text('Keep'),
        ),
      ),
    );
  }
}
