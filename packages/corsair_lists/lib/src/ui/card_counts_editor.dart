import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/card_lists_cubit.dart';
import '../cubit/card_lists_state.dart';
import 'copies_stepper.dart';
import 'lists_notice.dart';

/// What [card] costs, and how many copies of it the player owns, wants, and
/// plans to buy.
///
/// Expects a [CardListsCubit] above it in the widget tree.
class CardCountsEditor extends StatelessWidget {
  /// Creates the controls for [card].
  const CardCountsEditor({required this.card, this.prices, super.key});

  /// The card.
  final CardDefinition card;

  /// The prices of the pack, if it has some.
  final CardPrices? prices;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<CardListsCubit, CardListsState>(
        builder: (context, state) => switch (state) {
          CardListsLoading() => const Center(
            child: RealmSpinner(semanticsLabel: 'Loading your lists'),
          ),
          CardListsFailure(:final message) => Text(
            'Could not load your lists. $message',
            style: context.texts.small,
          ),
          CardListsReady() => _buildReady(context, state),
        },
      );

  Widget _price(BuildContext context, CardPrices prices) {
    final texts = context.texts;
    final cents = prices.centsOf(card.id);
    return Padding(
      key: const ValueKey('corsair_lists_card_price'),
      padding: const .fromLTRB(0, 8, 10, 6),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Wrap(
            alignment: .spaceBetween,
            spacing: 12,
            children: [
              Text('Market price', style: texts.label),
              Text(
                cents == null ? 'Not known' : prices.format(cents),
                style: texts.name,
              ),
            ],
          ),
          Text(prices.source, style: texts.small),
        ],
      ),
    );
  }

  Widget _buildReady(BuildContext context, CardListsReady state) {
    final cubit = context.read<CardListsCubit>();
    final counts = state.lists[card.id];

    Widget row(
      String name,
      String label,
      String what,
      int copies,
      ValueChanged<int> onStep,
    ) => Row(
      children: [
        Expanded(child: Text(label, style: context.texts.label)),
        CopiesStepper(
          name: 'corsair_lists_card_$name',
          what: what,
          copies: copies,
          onStep: onStep,
        ),
      ],
    );

    return Container(
      key: const ValueKey('corsair_lists_card_counts'),
      padding: const .fromLTRB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: context.colors.sunken,
        borderRadius: Leaf.small,
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (prices case final prices?) _price(context, prices),
          row(
            'owned',
            'I own',
            'copies owned',
            counts.owned,
            (n) => unawaited(cubit.step(card.id, owned: n)),
          ),
          row(
            'wanted',
            'Want list',
            'copies wanted',
            counts.wanted,
            (n) => unawaited(cubit.step(card.id, wanted: n)),
          ),
          row(
            'to_buy',
            'Buy list',
            'copies to buy',
            counts.toBuy,
            (n) => unawaited(cubit.step(card.id, toBuy: n)),
          ),
          Padding(
            padding: const .only(right: 10),
            child: ListsNotice(state: state),
          ),
        ],
      ),
    );
  }
}
