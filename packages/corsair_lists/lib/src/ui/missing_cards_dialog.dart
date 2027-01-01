import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/card_lists_cubit.dart';
import '../cubit/card_lists_state.dart';
import 'copy_cards.dart';
import 'price_texts.dart';

/// Shows which cards of [deck] the player does not own, and puts them on the
/// buy list or the want list.
///
/// Expects a [CardListsCubit] above [context].
Future<void> showMissingCardsDialog(
  BuildContext context, {
  required DeckList deck,
  required CardCatalog catalog,
}) {
  final cubit = context.read<CardListsCubit>();
  return showRealmDialog<void>(
    context: context,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: CardMentionPage(
        child: _MissingCardsDialog(deck: deck, catalog: catalog),
      ),
    ),
  );
}

class _MissingCardsDialog extends StatelessWidget {
  const _MissingCardsDialog({required this.deck, required this.catalog});

  final DeckList deck;
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<CardListsCubit, CardListsState>(
        builder: (context, state) {
          final missing = switch (state) {
            CardListsReady(:final lists) => missingFromDeck(deck, lists),
            CardListsLoading() || CardListsFailure() => const <MissingCard>[],
          };
          return RealmDialog(
            key: const ValueKey('corsair_lists_missing_dialog'),
            title: const Text('Missing Cards'),
            content: switch (state) {
              CardListsLoading() => const Center(
                child: RealmSpinner(semanticsLabel: 'Loading your lists'),
              ),
              CardListsFailure(:final message) => Text(
                'Could not load your lists. $message',
              ),
              CardListsReady(:final lists) => RealmSelectionArea(
                child: _content(context, missing, lists),
              ),
            },
            actions: [
              _button(
                context,
                'close',
                'Close',
                RealmButton.quiet,
                () => Navigator.of(context).pop(),
              ),
              if (missing.isNotEmpty) ...[
                _button(
                  context,
                  'want',
                  'Add to Want List',
                  RealmButton.soft,
                  () => _add(context, onWantList: true),
                ),
                _button(
                  context,
                  'buy',
                  'Add to Buy List',
                  RealmButton.new,
                  () => _add(context, onWantList: false),
                ),
              ],
            ],
          );
        },
      );

  Future<void> _add(BuildContext context, {required bool onWantList}) async {
    final cubit = context.read<CardListsCubit>();
    final toasts = RealmToasts.of(context);
    Navigator.of(context).pop();
    await cubit.addMissing(deck, onWantList: onWantList);
    toasts.show(switch (cubit.state) {
      CardListsReady(:final problem?) => 'That was not saved. $problem',
      CardListsReady() =>
        onWantList
            ? 'The missing cards are on your want list.'
            : 'The missing cards are on your buy list.',
      CardListsLoading() || CardListsFailure() => 'That was not saved.',
    });
  }

  static Widget _button(
    BuildContext context,
    String name,
    String label,
    RealmButton Function({
      required VoidCallback? onPressed,
      required Widget child,
      Key? key,
    })
    create,
    VoidCallback onPressed,
  ) => Semantics(
    identifier: 'corsair_lists_missing_$name',
    child: create(
      key: ValueKey('corsair_lists_missing_$name'),
      onPressed: onPressed,
      child: Text(label),
    ),
  );

  Widget _content(
    BuildContext context,
    List<MissingCard> missing,
    CardLists lists,
  ) {
    final texts = context.texts;
    if (missing.isEmpty) {
      return Text('You own every card of "${deck.name}".');
    }
    final prices = catalog.manifest.prices;
    final toBuy = {for (final card in missing) card.cardId: card.missing};
    final copies = missing.fold(0, (sum, card) => sum + card.missing);
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 10,
      children: [
        Text(
          '"${deck.name}" needs $copies more '
          '${copies == 1 ? 'copy' : 'copies'} than you own.',
        ),
        if (prices != null)
          Column(
            key: const ValueKey('corsair_lists_missing_price'),
            crossAxisAlignment: .stretch,
            children: [
              Text('To buy: ${priceTotalText(prices, toBuy)}.'),
              Text(prices.source, style: texts.small),
            ],
          ),
        if (lists.counts.values.every((counts) => counts.owned == 0))
          Text(
            'You have not entered any card you own yet. You can paste a list '
            'of them under "My Lists" in the catalog.',
            style: texts.small,
          ),
        Align(
          alignment: .centerLeft,
          child: NamedButton(
            name: 'corsair_lists_missing_copy',
            kind: RealmButton.quiet,
            onPressed: () => unawaited(
              copyCards(context, catalog, toBuy, done: pasteIntoCardmarket),
            ),
            icon: RealmIcons.copy,
            label: 'Copy for Cardmarket',
          ),
        ),
        for (final card in missing)
          CardMention(
            key: ValueKey('corsair_lists_missing_card_${card.cardId}'),
            card: catalog[card.cardId],
            child: Row(
              crossAxisAlignment: .start,
              spacing: 12,
              children: [
                Text('${card.missing}×', style: texts.name),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(catalog[card.cardId]?.name ?? card.cardId),
                      Text(
                        [
                          card.cardId,
                          'you own ${card.owned} of ${card.needed}',
                          if (prices?.centsOf(card.cardId) case final cents?)
                            prices!.format(cents) +
                                (card.missing > 1 ? ' each' : ''),
                        ].join(' • '),
                        style: texts.small,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
