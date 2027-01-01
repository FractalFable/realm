import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_helper_cubit.dart';
import '../cubit/deck_helper_state.dart';
import 'helper_cards.dart';
import 'helper_setup.dart';

/// What the helper found: which cards to take out and to put in, and what that
/// is worth.
class HelperAdviceView extends StatelessWidget {
  const HelperAdviceView({
    required this.cubit,
    required this.state,
    required this.advice,
    required this.art,
    required this.onOpenCard,
    super.key,
  });

  final DeckHelperCubit cubit;
  final DeckHelperState state;
  final HelperAdvice advice;
  final HelperCardArt art;
  final void Function(CardDefinition card) onOpenCard;

  @override
  Widget build(BuildContext context) {
    final HelperAdvice(:deck, :isBetter, :wasFilledUp, :result) = advice;
    final texts = context.texts;
    final colors = context.colors;
    // What the player brought, not what the helper filled it up with.
    final changes = deckDifference(state.deck!, deck).entries.toList()
      ..sort((a, b) => b.value.abs().compareTo(a.value.abs()));
    final into = [
      for (final change in changes)
        if (change.value > 0) change,
    ];
    final out = [
      for (final change in changes)
        if (change.value < 0) change,
    ];
    return TitledCard(
      icon: RealmIcons.sparkle,
      title: state.isRunning ? 'Advice of the last search' : 'Advice',
      children: [
        Semantics(
          identifier: 'corsair_helper_result',
          liveRegion: true,
          child: Text(_headline, style: texts.name),
        ),
        Text(_details, style: texts.small),
        Text(
          'Bots play both sides of these matches. That compares versions of '
          'your deck, but says little about how often you will win with it.',
          style: texts.small,
        ),
        if (into.isNotEmpty) ...[
          Text(
            wasFilledUp ? 'Put in' : 'Put in (${_total(into)})',
            style: texts.label,
          ),
          HelperCardGrid(
            children: [
              for (final MapEntry(key: id, value: copies) in into)
                HelperCard(
                  key: ValueKey('in_$id'),
                  card: cubit.catalog.require(id),
                  copies: '+$copies',
                  copiesColor: (colors.leafSoft, colors.onLeafSoft),
                  words: cubit.catalog.words,
                  art: art,
                  onOpen: () => onOpenCard(cubit.catalog.require(id)),
                  action: _NotThis(
                    card: cubit.catalog.require(id),
                    cubit: cubit,
                    state: state,
                  ),
                ),
            ],
          ),
        ],
        if (out.isNotEmpty) ...[
          Text('Take out (${_total(out)})', style: texts.label),
          HelperCardGrid(
            children: [
              for (final MapEntry(key: id, value: copies) in out)
                HelperCard(
                  key: ValueKey('out_$id'),
                  card: cubit.catalog.require(id),
                  copies: '−${copies.abs()}',
                  copiesColor: (colors.dangerSoft, colors.onDangerSoft),
                  words: cubit.catalog.words,
                  art: art,
                  onOpen: () => onOpenCard(cubit.catalog.require(id)),
                ),
            ],
          ),
        ],
        if (isBetter) ...[
          Text('What helped, step by step', style: texts.label),
          for (final swap in result.swaps)
            TextWithCardNames(
              swapText(swap, cubit.catalog),
              style: texts.small,
            ),
          Text(
            'Each step looks a little better here than it is, because the best '
            'of several was chosen.',
            style: texts.small,
          ),
        ],
        if (advice.saving == .failed)
          Semantics(
            liveRegion: true,
            child: Text(
              'The deck could not be saved. Try again.',
              style: TextStyle(color: colors.danger),
            ),
          ),
        if (_isOutdated)
          const Text(
            'This advice does not fit what you keep, don’t want, or own now. '
            'Search again to change that.',
          ),
        if (advice.hasNewDeck)
          NamedButton(
            name: 'corsair_helper_save',
            label: switch (advice.saving) {
              .notYet || .failed => 'Save as a new deck',
              .now => 'Saving',
              .done => 'Saved',
            },
            icon: advice.saving == .done ? RealmIcons.check : RealmIcons.save,
            kind: RealmButton.new,
            onPressed:
                !_isOutdated &&
                    (advice.saving == .notYet || advice.saving == .failed)
                ? () => unawaited(cubit.save())
                : null,
          ),
      ],
    );
  }

  /// Whether the player has marked cards or limited the new ones since then, and
  /// the advice goes against that.
  bool get _isOutdated => deckDifference(state.deck!, advice.deck).entries.any(
    (change) => change.value > 0
        ? state.avoid.contains(normalizeBaseCardId(change.key)) ||
              _isNotOwned(normalizeBaseCardId(change.key))
        : state.keep.contains(normalizeBaseCardId(change.key)),
  );

  /// Whether [advice] has more copies of a card than the player owns, although
  /// only owned ones may come in.
  bool _isNotOwned(String base) {
    final owned = state.ownedLimit;
    return owned != null &&
        advice.deck.mainDeck
                .where((entry) => normalizeBaseCardId(entry.cardId) == base)
                .fold(0, (sum, entry) => sum + entry.count) >
            (owned[base] ?? 0);
  }

  static int _total(List<MapEntry<String, int>> changes) =>
      changes.fold(0, (sum, change) => sum + change.value.abs());

  String get _headline {
    final HelperAdvice(:isBetter, :wasFilledUp, :result) = advice;
    final before = percentText(result.before);
    final after = percentText(result.after);
    return switch ((isBetter, wasFilledUp)) {
      (true, true) => 'The bot wins $after of its matches with the new deck',
      (true, false) => 'The bot wins $after of its matches instead of $before',
      (false, true) =>
        'A first version. The bot wins $before of its matches with it',
      (false, false) =>
        'Nothing clearly better found. The bot wins $before of its matches',
    };
  }

  String get _details {
    final HelperAdvice(:isBetter, :wasFilledUp, :result) = advice;
    final gain = (result.gain * 100).round();
    final margin = (result.gainMargin * 100).ceil();
    const weak =
        'Against opponents who play well, this deck still loses nearly every '
        'match. So here they played worse than the bot can, and only the '
        'difference counts.';
    return [
      if (isBetter && wasFilledUp)
        '$gain points more than the first version, plus or minus $margin.'
      else if (isBetter)
        'The gain of $gain points can be off by $margin.'
      else if (wasFilledUp)
        'A longer search can still find better cards.'
      else
        'A longer search, fewer marked cards, or more changes can still help.',
      if (advice.isAgainstWeakPlayers) weak,
    ].join(' ');
  }
}

class _NotThis extends StatelessWidget {
  const _NotThis({
    required this.card,
    required this.cubit,
    required this.state,
  });

  final CardDefinition card;
  final DeckHelperCubit cubit;
  final DeckHelperState state;

  @override
  Widget build(BuildContext context) => Align(
    alignment: .centerLeft,
    child: Semantics(
      identifier: 'corsair_helper_avoid_${card.id}',
      label: card.nameWithId,
      child: RealmChip(
        key: ValueKey('corsair_helper_avoid_${card.id}'),
        selected: state.avoid.contains(card.baseCardId),
        onSelected: state.isRunning
            ? null
            : (value) => cubit.setAvoided(card.id, isAvoided: value),
        child: const Text('Don’t want'),
      ),
    ),
  );
}
