import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/voyage_cubit.dart';
import 'voyage_card_picker.dart';
import 'voyage_parts.dart';
import 'voyage_texts.dart';

/// What all the places without a fight need.
abstract class _StopView extends StatelessWidget {
  const _StopView({
    required this.cubit,
    required this.run,
    required this.cardBuilder,
    super.key,
  });

  /// Takes the steps of the player.
  final VoyageCubit cubit;

  /// The voyage so far.
  final VoyageRun run;

  /// Draws the cards.
  final VoyageCardBuilder cardBuilder;

  VoyageEngine get engine => cubit.engine;

  /// A card that the player could get.
  Widget offer(String id, {required Widget button, String? price}) {
    final has = run.deck[id] ?? 0;
    return VoyageCard(
      key: ValueKey('corsair_voyage_offer_$id'),
      picture: cardBuilder(engine.cardIn(run, id)),
      captions: [
        if (engine.isCustom(id)) 'Rare: only on voyages',
        if (has > 0) 'You have $has',
        ?price,
        ?upgradesText(engine.cardIn(run, id)),
      ],
      button: button,
    );
  }

  /// The Leader whom the player has just beaten, if they can now set out with
  /// it.
  List<Widget> _unlocked() => switch (engine.unlockedIn(run)) {
    null => const [],
    final leader => [
      VoyageSection(
        key: const ValueKey('corsair_voyage_unlocked'),
        icon: RealmIcons.compass,
        title: 'A ${engine.base.words.leader} for your next voyages',
        children: [
          Text(
            'You have beaten ${leader.nameWithId}. When you start a new '
            'voyage, you can choose this ${engine.base.words.leader}.',
          ),
          VoyageGrid(children: [VoyageCard(picture: cardBuilder(leader))]),
        ],
      ),
    ],
  };

  Widget _leave(String label) => VoyageButton(
    name: 'corsair_voyage_leave',
    label: label,
    icon: RealmIcons.sailboat,
    onPressed: () => cubit.act(engine.leave),
  );
}

/// The loot after a fight, or a treasure on the way.
class VoyageRewardView extends _StopView {
  /// Creates a [VoyageRewardView].
  const VoyageRewardView({
    required super.cubit,
    required super.run,
    required super.cardBuilder,
    required this.reward,
    super.key,
  });

  /// What there is to take.
  final AtReward reward;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text(
          reward.gold > 0 ? 'You have won!' : 'A treasure',
          style: context.texts.title,
        ),
      ),
      if (reward.gold > 0)
        Text(
          'You get ${reward.gold} gold, more for each '
          '${engine.base.words.life} card that you had left.',
        ),
      if (reward.treasures.isNotEmpty)
        VoyageSection(
          icon: RealmIcons.package,
          title: 'Choose a treasure',
          children: [
            for (final id in reward.treasures)
              TreasureTile(
                treasure: engine.treasure(id),
                button: VoyageButton(
                  name: 'corsair_voyage_take_$id',
                  label: 'Take It',
                  kind: RealmButton.soft,
                  onPressed: () =>
                      cubit.act((run) => engine.takeTreasure(run, id)),
                ),
              ),
          ],
        ),
      if (reward.cards.isNotEmpty)
        VoyageSection(
          icon: RealmIcons.cards,
          title: 'Choose a card',
          children: [
            const Text('$copiesPerOffer copies of it join your deck.'),
            VoyageGrid(
              children: [
                for (final id in reward.cards)
                  offer(
                    id,
                    button: VoyageButton(
                      name: 'corsair_voyage_take_$id',
                      label: 'Take It',
                      kind: RealmButton.soft,
                      onPressed: () =>
                          cubit.act((run) => engine.takeCard(run, id)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ..._unlocked(),
      _leave(
        reward.cards.isEmpty && reward.treasures.isEmpty
            ? 'Sail On'
            : 'Leave the Rest',
      ),
    ],
  );
}

/// A market, where gold buys cards, treasures, and services.
class VoyageMarketView extends _StopView {
  /// Creates a [VoyageMarketView].
  const VoyageMarketView({
    required super.cubit,
    required super.run,
    required super.cardBuilder,
    required this.market,
    super.key,
  });

  /// What is for sale.
  final AtMarket market;

  int _price(int price) => engine.priceIn(run, price);

  VoidCallback? _ifRich(int price, VoidCallback buy) =>
      run.gold >= price ? buy : null;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text('The market', style: context.texts.title),
      ),
      if (market.cards.isNotEmpty)
        VoyageSection(
          icon: RealmIcons.cards,
          title: 'Cards',
          children: [
            const Text('You get $copiesPerOffer copies of each.'),
            VoyageGrid(
              children: [
                for (final id in market.cards)
                  offer(
                    id,
                    button: VoyageButton(
                      name: 'corsair_voyage_buy_$id',
                      label: '${engine.priceOf(run, id)} Gold',
                      icon: RealmIcons.coins,
                      kind: RealmButton.soft,
                      onPressed: _ifRich(
                        engine.priceOf(run, id),
                        () => cubit.act((run) => engine.buyCard(run, id)),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      if (market.treasures.isNotEmpty)
        VoyageSection(
          icon: RealmIcons.package,
          title: 'Treasures',
          children: [
            for (final id in market.treasures)
              TreasureTile(
                treasure: engine.treasure(id),
                button: VoyageButton(
                  name: 'corsair_voyage_buy_$id',
                  label: '${_price(VoyagePrices.treasure)} Gold',
                  icon: RealmIcons.coins,
                  kind: RealmButton.soft,
                  onPressed: _ifRich(
                    _price(VoyagePrices.treasure),
                    () => cubit.act((run) => engine.buyTreasure(run, id)),
                  ),
                ),
              ),
          ],
        ),
      if (market.hasUpgrade || market.hasRemoval)
        VoyageSection(
          icon: RealmIcons.magicWand,
          title: 'Work on your deck',
          children: [
            if (market.hasUpgrade)
              VoyageButton(
                name: 'corsair_voyage_upgrade',
                label: 'Upgrade a Card: ${_price(VoyagePrices.upgrade)} Gold',
                icon: RealmIcons.arrowUp,
                onPressed: _ifRich(
                  _price(VoyagePrices.upgrade),
                  () => unawaited(
                    chooseUpgrade(context, cubit, run, cardBuilder),
                  ),
                ),
              ),
            if (market.hasRemoval)
              VoyageButton(
                name: 'corsair_voyage_remove',
                label: 'Remove a Card: ${_price(VoyagePrices.removal)} Gold',
                icon: RealmIcons.remove,
                onPressed: _ifRich(
                  _price(VoyagePrices.removal),
                  () => unawaited(
                    chooseRemoval(context, cubit, run, cardBuilder),
                  ),
                ),
              ),
          ],
        ),
      _leave('Leave the Market'),
    ],
  );
}

/// The harbor before a boss, where the player does one thing.
class VoyageHarborView extends _StopView {
  /// Creates a [VoyageHarborView].
  const VoyageHarborView({
    required super.cubit,
    required super.run,
    required super.cardBuilder,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final isWhole = run.lives >= maxVoyageLives;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        Semantics(
          header: true,
          child: Text('A quiet harbor', style: context.texts.title),
        ),
        const Text(
          'The boss of this sea is close. There is time for one thing.',
        ),
        VoyageButton(
          name: 'corsair_voyage_rest',
          label: isWhole ? 'Rest: You Have All Lives' : 'Rest: Win Back a Life',
          icon: RealmIcons.campfire,
          kind: RealmButton.soft,
          onPressed: isWhole ? null : () => cubit.act(engine.rest),
        ),
        VoyageButton(
          name: 'corsair_voyage_upgrade',
          label: 'Upgrade a Card',
          icon: RealmIcons.arrowUp,
          kind: RealmButton.soft,
          onPressed: () =>
              unawaited(chooseUpgrade(context, cubit, run, cardBuilder)),
        ),
        VoyageButton(
          name: 'corsair_voyage_remove',
          label: 'Remove a Card',
          icon: RealmIcons.remove,
          kind: RealmButton.soft,
          onPressed: () =>
              unawaited(chooseRemoval(context, cubit, run, cardBuilder)),
        ),
        _leave('Do Nothing'),
      ],
    );
  }
}

/// Something that happens on the way, with a choice.
class VoyageEncounterView extends _StopView {
  /// Creates a [VoyageEncounterView].
  const VoyageEncounterView({
    required super.cubit,
    required super.run,
    required super.cardBuilder,
    required this.encounter,
    super.key,
  });

  /// What happens.
  final VoyageEncounter encounter;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text(encounter.title, style: context.texts.title),
      ),
      Text(encounter.text),
      for (final (index, choice) in encounter.choices.indexed)
        _Choice(
          name: 'corsair_voyage_choice_$index',
          choice: choice,
          onPressed: engine.canChoose(run, choice)
              ? () => cubit.act((run) => engine.choose(run, index))
              : null,
        ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.name,
    required this.choice,
    required this.onPressed,
  });

  final String name;
  final EncounterChoice choice;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: RealmCard(
      key: ValueKey(name),
      child: RealmTile(
        padding: const .symmetric(horizontal: 16, vertical: 8),
        title: Text(choice.label),
        subtitle: Text(
          onPressed == null
              ? '${choiceText(choice)}. Not possible now.'
              : choiceText(choice),
        ),
        trailing: const Icon(RealmIcons.chevronRight),
        isEnabled: onPressed != null,
        onPressed: onPressed,
      ),
    ),
  );
}

/// What an encounter has changed.
class VoyageNewsView extends _StopView {
  /// Creates a [VoyageNewsView].
  const VoyageNewsView({
    required super.cubit,
    required super.run,
    required super.cardBuilder,
    required this.stop,
    super.key,
  });

  /// One sentence for each change, and the cards that are new or better.
  final AfterEncounter stop;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      Semantics(
        header: true,
        child: Text('What happened', style: context.texts.title),
      ),
      for (final line in stop.news)
        Align(alignment: .centerLeft, child: Text(line)),
      if (stop.cards.isNotEmpty)
        VoyageGrid(
          children: [
            for (final id in stop.cards)
              VoyageCard(
                key: ValueKey('corsair_voyage_news_$id'),
                picture: cardBuilder(engine.cardIn(run, id)),
                captions: [
                  counted(run.deck[id] ?? 0, 'copy', 'copies'),
                  ?upgradesText(engine.cardIn(run, id)),
                ],
              ),
          ],
        ),
      _leave('Sail On'),
    ],
  );
}

/// The end of a voyage.
class VoyageOverView extends _StopView {
  /// Creates a [VoyageOverView].
  const VoyageOverView({
    required super.cubit,
    required super.run,
    required super.cardBuilder,
    required this.hasWon,
    super.key,
  });

  /// Whether the last boss is beaten.
  final bool hasWon;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      Icon(
        hasWon ? RealmIcons.trophy : RealmIcons.heartBreak,
        size: 56,
        color: hasWon ? context.colors.ember : context.colors.inkSoft,
      ),
      Semantics(
        header: true,
        child: Text(
          hasWon ? 'All three seas are yours!' : 'The voyage is over',
          style: context.texts.title,
          textAlign: .center,
        ),
      ),
      Text(
        'You won ${counted(run.wins, 'fight')} on level ${run.level} with '
        '${engine.leaderIn(run).nameWithId} '
        '${hasWon ? 'and beat every boss.' : 'and came as far as sea '
                  '${run.sea}.'} '
        'Have a last look at your deck, or set out again.',
        textAlign: .center,
      ),
      if (hasWon) ...[_news(), ..._unlocked()],
      VoyageButton(
        name: 'corsair_voyage_again',
        label: 'New Voyage',
        icon: RealmIcons.sailboat,
        kind: RealmButton.new,
        onPressed: cubit.startAgain,
      ),
    ],
  );

  /// What winning brings for the next voyages.
  Widget _news() => VoyageSection(
    icon: RealmIcons.trophy,
    title: run.level < maxVoyageLevel
        ? 'Level ${run.level + 1} is open'
        : 'You have won on the highest level',
    children: [
      if (run.level < maxVoyageLevel)
        for (final rule in engine.rulesOf(run.level + 1)) Text(rule),
      Text(
        'You can now set out with any ${engine.base.words.leader}, not only '
        'with one of three.',
      ),
    ],
  );
}
