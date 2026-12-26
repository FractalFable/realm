import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/card_lists_cubit.dart';
import '../cubit/card_lists_state.dart';
import 'copies_stepper.dart';
import 'lists_notice.dart';

/// How many copies of [card] the player owns, wants, and plans to buy.
///
/// Expects a [CardListsCubit] above it in the widget tree.
class CardCountsEditor extends StatelessWidget {
  /// Creates the controls for [card].
  const CardCountsEditor({required this.card, super.key});

  /// The card.
  final CardDefinition card;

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
