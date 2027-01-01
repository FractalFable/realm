import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_helper_cubit.dart';
import '../cubit/deck_helper_state.dart';
import '../cubit/meta_state.dart';
import 'meta_labels.dart';

/// What the helper may do, and how far it is.
class HelperSetup extends StatelessWidget {
  const HelperSetup({required this.cubit, required this.state, super.key});

  final DeckHelperCubit cubit;
  final DeckHelperState state;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final isWhole = state.missingCards == 0;
    final lacking = state.isRunning ? 0 : cubit.lackingCards;
    return TitledCard(
      icon: RealmIcons.magicWand,
      title: isWhole
          ? 'Make it win more'
          : state.isFromLeader
          ? 'Build a deck'
          : 'Finish this deck',
      children: [
        for (final issue in state.issues)
          Text(issue.message, style: TextStyle(color: context.colors.danger)),
        if (state.issues.isNotEmpty)
          const Text('Fix this in the deck builder first.'),
        if (state.run case final run?)
          _Progress(run: run, cubit: cubit)
        else ...[
          if (isWhole) ...[
            Text('Cards that may change', style: texts.label),
            RealmSegments<HelperReach>(
              segments: [
                for (final reach in HelperReach.values)
                  RealmSegment(
                    value: reach,
                    key: ValueKey('corsair_helper_reach_${reach.name}'),
                    identifier: 'corsair_helper_reach_${reach.name}',
                    child: Text(reach.label),
                  ),
              ],
              selected: state.reach,
              onSelected: cubit.setReach,
            ),
          ],
          Text('Search', style: texts.label),
          RealmSegments<MetaEffort>(
            segments: [
              for (final effort in MetaEffort.values)
                RealmSegment(
                  value: effort,
                  key: ValueKey('corsair_helper_effort_${effort.name}'),
                  identifier: 'corsair_helper_effort_${effort.name}',
                  child: Text(effort.label),
                ),
            ],
            selected: state.effort,
            onSelected: cubit.setEffort,
          ),
          Text(
            'The strongest bot plays both sides of '
            '${_thousands(state.effort.effort.maxGames)} matches at most. You '
            'can use the rest of the app meanwhile.',
            style: texts.small,
          ),
          _OwnedOnly(cubit: cubit, state: state, lacking: lacking),
          if (state.avoid.isNotEmpty) _Avoided(cubit: cubit, state: state),
          if (state.included.isEmpty && state.opponents.isNotEmpty)
            const Text('Choose at least one deck to play against.'),
          if (state.hasFailed)
            Semantics(
              liveRegion: true,
              child: Text(
                'The run broke off, because there are too few cards for this '
                'deck or the computer cannot play one of them.',
                style: TextStyle(color: context.colors.danger),
              ),
            ),
          NamedButton(
            name: 'corsair_helper_start',
            label: isWhole
                ? 'Find better cards'
                : state.isFromLeader
                ? 'Build the deck'
                : 'Finish the deck',
            icon: RealmIcons.sparkle,
            kind: RealmButton.new,
            onPressed: state.canRun && lacking == 0
                ? () => unawaited(cubit.help())
                : null,
          ),
          if (state.isFromLeader)
            HelperRandomButton(cubit: cubit, state: state),
        ],
      ],
    );
  }

  static String _thousands(int number) => number < 1000
      ? '$number'
      : '${number ~/ 1000},${'${number % 1000}'.padLeft(3, '0')}';
}

/// Whether only cards that the player owns may come in, and what stands in the
/// way of that.
class _OwnedOnly extends StatelessWidget {
  const _OwnedOnly({
    required this.cubit,
    required this.state,
    required this.lacking,
  });

  final DeckHelperCubit cubit;
  final DeckHelperState state;
  final int lacking;

  @override
  Widget build(BuildContext context) {
    final hasCards = state.hasOwned;
    final leader = cubit.catalog[state.deck?.leaderId ?? ''];
    final problem = lacking == 0
        ? null
        : 'There are $lacking ${lacking == 1 ? 'card' : 'cards'} too few for a '
              'whole deck'
              '${state.isOwnedOnly ? ' among those you own' : ''}.';
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Semantics(
          identifier: 'corsair_helper_owned',
          child: RealmCheckTile(
            key: const ValueKey('corsair_helper_owned'),
            padding: .zero,
            title: const Text('Only add cards that I own'),
            subtitle: Text(
              state.owned == null
                  ? 'Your card lists are not loaded. Open "My Lists" in the '
                        'catalog to see why.'
                  : !hasCards
                  ? 'Enter your cards first: in the catalog, under "My Lists".'
                  : state.isFromLeader
                  ? 'As many copies as your list of owned cards has.'
                  : 'Cards that the deck has already may stay.',
            ),
            value: state.isOwnedOnly,
            // Whoever has turned it on can always turn it off.
            onChanged: hasCards || state.isOwnedOnly
                ? (value) => cubit.setOwnedOnly(isOwnedOnly: value)
                : null,
          ),
        ),
        if (state.isOwnedOnly &&
            hasCards &&
            leader != null &&
            !state.owned!.containsKey(leader.baseCardId))
          Text(
            '${leader.nameWithId} is not on your list of owned cards.',
            style: context.texts.small,
          ),
        if (problem != null)
          Semantics(
            liveRegion: true,
            child: Text(
              problem,
              key: const ValueKey('corsair_helper_lacking'),
              style: TextStyle(color: context.colors.danger),
            ),
          ),
      ],
    );
  }
}

/// Builds a deck for a Leader that nobody had to choose.
class HelperRandomButton extends StatelessWidget {
  const HelperRandomButton({
    required this.cubit,
    required this.state,
    super.key,
  });

  final DeckHelperCubit cubit;
  final DeckHelperState state;

  @override
  Widget build(BuildContext context) {
    final leader = cubit.catalog.words.leader;
    return NamedButton(
      name: 'corsair_helper_random',
      label: state.deck == null
          ? 'Build a deck for a random $leader'
          : 'Build one for another random $leader',
      icon: RealmIcons.shuffle,
      onPressed: cubit.leadersFor(state.format).isEmpty
          ? null
          : () => unawaited(cubit.build(format: state.format)),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.run, required this.cubit});

  final HelperRun run;
  final DeckHelperCubit cubit;

  @override
  Widget build(BuildContext context) {
    final text = run.isChecking
        ? 'Checking the result in new matches'
        : 'Trying other cards';
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Text(text, style: context.texts.label),
        RealmProgressBar(value: run.progress, semanticsLabel: text),
        Text(timeLeftText(run.timeLeft), style: context.texts.small),
        if (run.swaps.isNotEmpty) ...[
          Text('Found so far', style: context.texts.label),
          for (final swap in run.swaps)
            TextWithCardNames(
              swapText(swap, cubit.catalog),
              style: context.texts.small,
            ),
        ],
        NamedButton(
          name: 'corsair_helper_stop',
          label: 'Stop',
          icon: RealmIcons.close,
          onPressed: cubit.stop,
        ),
      ],
    );
  }
}

/// A change in words, with how much it seemed to help.
List<CardTextPart> swapText(DeckSwap swap, CardCatalog catalog) {
  List<CardTextPart> cards(int sign) => [
    for (final (index, MapEntry(key: id, value: copies))
        in swap.changes.entries
            .where((change) => change.value.sign == sign)
            .indexed) ...[
      (text: '${index > 0 ? ', ' : ''}${copies.abs()}× ', card: null),
      (text: catalog.require(id).nameWithId, card: catalog.require(id)),
    ],
  ];
  return [
    ...cards(1),
    (text: ' for ', card: null),
    ...cards(-1),
    (text: ': about +${(swap.gain * 100).round()} points', card: null),
  ];
}

class _Avoided extends StatelessWidget {
  const _Avoided({required this.cubit, required this.state});

  final DeckHelperCubit cubit;
  final DeckHelperState state;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    spacing: 8,
    children: [
      Text('Cards you don’t want', style: context.texts.label),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final id in state.avoid)
            CardMention(
              card: cubit.catalog.require(id),
              opens: false,
              child: RealmChip.action(
                key: ValueKey('corsair_helper_allow_$id'),
                icon: const Icon(RealmIcons.close),
                tooltip: 'Allow this card again',
                onPressed: () => cubit.setAvoided(id, isAvoided: false),
                child: Text(cubit.catalog.require(id).nameWithId),
              ),
            ),
        ],
      ),
    ],
  );
}

/// The decks of the meta, how the deck does against each of them, and how far
/// to trust that.
class HelperOpponents extends StatelessWidget {
  const HelperOpponents({required this.cubit, required this.state, super.key});

  final DeckHelperCubit cubit;
  final DeckHelperState state;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final results = cubit.catalog.manifest.results;
    final advice = state.advice;
    return TitledCard(
      icon: RealmIcons.chartBar,
      title: 'Against the meta',
      hint: results == null
          ? 'The decks that come with the cards, all equally often.'
          : 'One deck for each popular ${cubit.catalog.words.leader}, as often '
                'as people play it.',
      children: [
        if (state.opponents.isEmpty)
          const Text('There is no deck that is legal in this format.'),
        if (advice != null)
          Text(
            advice.isBetter
                ? 'How often the bot wins with your deck, before → after'
                : 'How often the bot wins with your deck',
            style: texts.label,
          ),
        for (final opponent in state.opponents)
          _Opponent(
            key: ValueKey(
              opponent.meta.deck.leaderId + opponent.meta.deck.name,
            ),
            cubit: cubit,
            state: state,
            opponent: opponent,
            place: advice?.opponents.indexOf(opponent.meta) ?? -1,
          ),
        if (results?.simulationError case final error?) ...[
          const RealmDivider(),
          Text('How far to trust this', style: texts.label),
          Text(
            trustText(error: error, evenError: results!.evenError ?? 0),
            style: texts.small,
          ),
        ],
      ],
    );
  }
}

/// What the known error of the simulation means for the advice.
String trustText({required double error, required double evenError}) {
  final points = (error * 100).round();
  final even = (evenError * 100).round();
  return points > even
      ? 'Where real results are known, this bot’s win rates are off by $points '
            'points on average. A guess of 50% would only be off by $even. So '
            'don’t take a win rate as a forecast. Use the advice to compare '
            'two versions of your deck, and try it yourself.'
      : 'Where real results are known, this bot’s win rates are off by $points '
            'points on average, and a guess of 50% by $even.';
}

class _Opponent extends StatelessWidget {
  const _Opponent({
    required this.cubit,
    required this.state,
    required this.opponent,
    required this.place,
    super.key,
  });

  final DeckHelperCubit cubit;
  final DeckHelperState state;
  final HelperOpponent opponent;

  /// Position in the matchups of the advice, or -1 if it has none.
  final int place;

  @override
  Widget build(BuildContext context) {
    final deck = opponent.meta.deck;
    final advice = state.advice;
    final advantage = opponent.botAdvantage;
    final points = ((advantage ?? 0) * 100).round();
    final leader = cubit.catalog.require(deck.leaderId);
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: Semantics(
            identifier: 'corsair_helper_opponent_${deck.leaderId}',
            child: RealmCheckTile(
              key: ValueKey('corsair_helper_opponent_${deck.leaderId}'),
              padding: .zero,
              title: Text(
                deck.name == leader.name ? leader.nameWithId : deck.name,
              ),
              subtitle: _subtitle(leader, deck, points),
              value: opponent.isIncluded,
              onChanged: state.isRunning
                  ? null
                  : (value) => cubit.setIncluded(opponent, isIncluded: value),
            ),
          ),
        ),
        if (advice != null && place >= 0)
          Text(
            advice.isBetter
                ? '${percentText(advice.result.matchupsBefore[place].wonShare)} → '
                      '${percentText(advice.result.matchupsAfter[place].wonShare)}'
                : percentText(advice.result.matchupsBefore[place].wonShare),
            style: context.texts.name,
          ),
      ],
    );
  }

  /// What the title does not say.
  Widget? _subtitle(CardDefinition leader, DeckList deck, int points) {
    final difference =
        'The bot wins ${points.abs()} points ${points < 0 ? 'less' : 'more'} '
        'with it than people do';
    final lines = [
      if (deck.name != leader.name) leader.nameWithId,
      if (opponent.isMisplayed) difference,
    ];
    return lines.isEmpty ? null : Text(lines.join('\n'));
  }
}
