import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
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
  VoyageOffer offer(String id, {required Widget button}) {
    final card = engine.cardIn(run, id);
    final has = run.deck[id] ?? 0;
    return VoyageOffer(
      id: id,
      card: card,
      words: engine.base.words,
      picture: cardBuilder(card),
      captions: [
        if (engine.isCustom(id)) 'Rare: only on voyages',
        if (has > 0) 'You have $has',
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

  /// What winning brings for the next voyages.
  Widget _news() => VoyageSection(
    icon: RealmIcons.trophy,
    tone: .gold,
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

  /// A treasure that the player could get.
  Widget treasureOffer(
    String id, {
    required String name,
    required VoidCallback? onPressed,
    int? price,
  }) {
    final treasure = engine.treasure(id);
    return VoyageChoice(
      name: name,
      icon: RealmIcons.package,
      picture: TreasurePicture(treasure, size: 76, isOn: onPressed != null),
      tone: .treasure,
      label: treasure.name,
      closed: _tooPoor,
      onPressed: onPressed,
      children: [Text(treasure.text), if (price != null) _Price(price)],
    );
  }

  /// The way on. It is the main one if [isLast] says that nothing else is left
  /// to do.
  Widget _leave(String label, {bool isLast = false}) => Center(
    // As narrow as it can be on a sheet, so that more of the island shows.
    widthFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 260),
      child: NamedButton(
        name: 'corsair_voyage_leave',
        label: label,
        icon: RealmIcons.sailboat,
        kind: isLast ? RealmButton.new : RealmButton.soft,
        onPressed: () => cubit.act(engine.leave),
      ),
    ),
  );
}

const _tooPoor = 'You do not have enough gold.';

/// What something costs.
class _Price extends StatelessWidget {
  const _Price(this.gold);

  final int gold;

  @override
  Widget build(BuildContext context) => Align(
    alignment: .centerLeft,
    child: OutcomeChip((
      text: '$gold gold',
      icon: RealmIcons.coins,
      kind: .gold,
    )),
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
  Widget build(BuildContext context) {
    final hasWon =
        engine.mapOf(run).rows[run.row][run.column!] != VoyagePlace.treasure;
    final isLast = reward.cards.isEmpty && reward.treasures.isEmpty;
    final leave = _leave(isLast ? 'Sail On' : 'Leave the Rest', isLast: isLast);
    final unlocked = [
      // A survival run goes on where a voyage would have been won.
      if (run.isSurvival && run.sea == voyageSeas && engine.hasCrossed(run))
        _news(),
      ..._unlocked(),
    ];
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        VoyageSheet(
          icon: hasWon ? RealmIcons.trophy : RealmIcons.package,
          tone: hasWon ? .gold : .treasure,
          title: hasWon ? 'You have won!' : 'A treasure',
          children: [
            if (hasWon) ...[
              GoldGain(reward.gold),
              Text(
                'This includes more for each ${engine.base.words.life} card that '
                'you had left.',
              ),
            ] else if (reward.gold > 0) ...[
              GoldGain(reward.gold),
              const Text(
                'You have every treasure that such islands hide, so you sell '
                'this one.',
              ),
            ],
            if (isLast && unlocked.isEmpty)
              Padding(padding: const .only(top: 8), child: leave),
          ],
        ),
        if (reward.treasures.isNotEmpty)
          VoyageSection(
            icon: RealmIcons.package,
            tone: .treasure,
            title: 'Choose a treasure',
            children: [
              VoyageChoices(
                children: [
                  for (final id in reward.treasures)
                    treasureOffer(
                      id,
                      name: 'corsair_voyage_take_$id',
                      onPressed: () =>
                          cubit.act((run) => engine.takeTreasure(run, id)),
                    ),
                ],
              ),
            ],
          ),
        if (reward.cards.isNotEmpty)
          VoyageSection(
            icon: RealmIcons.cards,
            title: 'Choose a card',
            children: [
              const Text('$copiesPerOffer copies of it join your deck.'),
              VoyageOffers(
                offers: [
                  for (final id in reward.cards)
                    offer(
                      id,
                      button: NamedButton(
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
        ...unlocked,
        if (!isLast || unlocked.isNotEmpty) leave,
      ],
    );
  }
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
      VoyageSheet(
        icon: RealmIcons.coins,
        tone: .gold,
        title: 'The market',
        children: [GoldText('You have ${run.gold} gold.')],
      ),
      if (market.cards.isNotEmpty)
        VoyageSection(
          icon: RealmIcons.cards,
          title: 'Cards',
          children: [
            const Text('You get $copiesPerOffer copies of each.'),
            VoyageOffers(
              offers: [
                for (final id in market.cards)
                  offer(
                    id,
                    button: NamedButton(
                      name: 'corsair_voyage_buy_$id',
                      label: '${engine.priceOf(run, id)} Gold',
                      icon: RealmIcons.coins,
                      iconColor: context.colors.ember,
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
          tone: .treasure,
          title: 'Treasures',
          children: [
            VoyageChoices(
              children: [
                for (final id in market.treasures)
                  treasureOffer(
                    id,
                    name: 'corsair_voyage_buy_$id',
                    price: _price(VoyagePrices.treasure),
                    onPressed: _ifRich(
                      _price(VoyagePrices.treasure),
                      () => cubit.act((run) => engine.buyTreasure(run, id)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      if (market.hasUpgrade || market.hasRemoval)
        VoyageSection(
          icon: RealmIcons.magicWand,
          tone: .upgrade,
          title: 'Work on your deck',
          children: [
            VoyageChoices(
              children: [
                if (market.hasUpgrade)
                  VoyageChoice(
                    name: 'corsair_voyage_upgrade',
                    icon: RealmIcons.arrowUp,
                    tone: .upgrade,
                    label: 'Upgrade a Card',
                    closed: _tooPoor,
                    onPressed: _ifRich(
                      _price(VoyagePrices.upgrade),
                      () => unawaited(
                        chooseUpgrade(context, cubit, run, cardBuilder),
                      ),
                    ),
                    children: [_Price(_price(VoyagePrices.upgrade))],
                  ),
                if (market.hasRemoval)
                  VoyageChoice(
                    name: 'corsair_voyage_remove',
                    icon: RealmIcons.remove,
                    tone: .card,
                    label: 'Remove a Card',
                    closed: _tooPoor,
                    onPressed: _ifRich(
                      _price(VoyagePrices.removal),
                      () => unawaited(
                        chooseRemoval(context, cubit, run, cardBuilder),
                      ),
                    ),
                    children: [_Price(_price(VoyagePrices.removal))],
                  ),
              ],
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
        const VoyageSheet(
          title: 'A quiet harbor',
          children: [
            Text('The boss of this sea is close. There is time for one thing.'),
          ],
        ),
        VoyageChoices(
          children: [
            VoyageChoice(
              name: 'corsair_voyage_rest',
              icon: RealmIcons.campfire,
              tone: .life,
              label: 'Rest',
              closed: 'You have all lives.',
              onPressed: isWhole ? null : () => cubit.act(engine.rest),
              children: const [Text('Win back a life.')],
            ),
            VoyageChoice(
              name: 'corsair_voyage_upgrade',
              icon: RealmIcons.arrowUp,
              tone: .upgrade,
              label: 'Upgrade a Card',
              onPressed: () =>
                  unawaited(chooseUpgrade(context, cubit, run, cardBuilder)),
              children: const [Text('All its copies get better.')],
            ),
            VoyageChoice(
              name: 'corsair_voyage_remove',
              icon: RealmIcons.remove,
              tone: .card,
              label: 'Remove a Card',
              onPressed: () =>
                  unawaited(chooseRemoval(context, cubit, run, cardBuilder)),
              children: const [
                Text('A smaller deck finds its best cards more often.'),
              ],
            ),
          ],
        ),
        _leave('Do Nothing'),
      ],
    );
  }
}

/// What an encounter has changed.
class VoyageNewsView extends _StopView {
  /// Creates a [VoyageNewsView].
  const VoyageNewsView({
    required super.cubit,
    required super.run,
    required super.cardBuilder,
    required this.smallCardBuilder,
    required this.stop,
    super.key,
  });

  /// Draws the cards that the sentences name.
  final VoyageCardBuilder smallCardBuilder;

  /// One sentence for each change, and the cards that are new or better.
  final AfterEncounter stop;

  @override
  Widget build(BuildContext context) {
    final leave = _leave('Sail On', isLast: true);
    final news = [
      for (final line in stop.news) (line, engine.cardInNews(run, line)),
    ];
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        VoyageSheet(
          title: 'What happened',
          children: [
            for (final (line, card) in news)
              if (card == null) GoldText(line),
            if (news.any((it) => it.$2 != null))
              // In one column, so that the pictures are below each other.
              Column(
                mainAxisSize: .min,
                crossAxisAlignment: .start,
                spacing: 10,
                children: [
                  for (final (index, (line, card)) in news.indexed)
                    if (card != null)
                      _CardNews(
                        line,
                        // One card can be in two sentences.
                        key: ValueKey('corsair_voyage_named_$index'),
                        card: card,
                        picture: smallCardBuilder(card),
                      ),
                ],
              ),
            for (final treasure in stop.treasures.map(engine.treasure)) ...[
              TreasurePicture(
                treasure,
                key: ValueKey('corsair_voyage_found_${treasure.id}'),
                size: 112,
              ),
              Text('You find ${treasure.name}. ${treasure.text}'),
            ],
            if (stop.cards.isEmpty)
              Padding(padding: const .only(top: 8), child: leave),
          ],
        ),
        if (stop.cards.isNotEmpty) ...[
          RealmCard(
            padding: const .all(16),
            child: VoyageGrid(
              children: [
                for (final id in stop.cards)
                  VoyageCard(
                    key: ValueKey('corsair_voyage_news_$id'),
                    picture: cardBuilder(engine.cardIn(run, id)),
                    captions: [counted(run.deck[id] ?? 0, 'copy', 'copies')],
                    cardText: upgradesText(engine.cardIn(run, id)),
                    words: engine.base.words,
                  ),
              ],
            ),
          ),
          leave,
        ],
      ],
    );
  }
}

/// A sentence about a [card], beside its picture. The mouse pointer on it shows
/// the card large, and a tap opens it.
class _CardNews extends StatelessWidget {
  const _CardNews(
    this.text, {
    required this.card,
    required this.picture,
    super.key,
  });

  final String text;
  final CardDefinition card;
  final Widget picture;

  /// Wide enough to recognize a card.
  static const double _pictureWidth = 72;

  @override
  Widget build(BuildContext context) => CardMention(
    card: card,
    child: Row(
      mainAxisSize: .min,
      spacing: 14,
      children: [
        // The sentence says the name already, also to whoever copies it.
        ExcludeSemantics(
          child: SelectionContainer.disabled(
            child: SizedBox(width: _pictureWidth, child: picture),
          ),
        ),
        Flexible(child: Text(text, textAlign: .start)),
      ],
    ),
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
      VoyageSheet(
        icon: hasWon ? RealmIcons.trophy : RealmIcons.heartBreak,
        tone: hasWon ? .gold : .life,
        title: hasWon
            ? 'All three seas are yours!'
            : run.isSurvival
            ? 'Your survival run is over'
            : 'The voyage is over',
        children: [
          Text(
            'You won ${counted(run.wins, 'fight')} on level ${run.level} with '
            '${engine.leaderIn(run).nameWithId} '
            '${hasWon ? 'and beat every boss.' : 'and came as far as sea '
                      '${run.sea}.'} '
            'Have a last look at your deck, or set out again.',
          ),
          if (run.isSurvival && run.wins > 0)
            Text(
              run.wins >= cubit.survivedOn(run.level)
                  ? 'This is your record on level ${run.level}.'
                  : 'Your record on level ${run.level}: '
                        '${counted(cubit.survivedOn(run.level), 'fight')} won.',
              key: const ValueKey('corsair_voyage_record'),
              style: context.texts.label,
            ),
          Padding(
            padding: const .only(top: 8),
            child: NamedButton(
              name: 'corsair_voyage_again',
              label: 'New Voyage',
              icon: RealmIcons.sailboat,
              kind: RealmButton.new,
              onPressed: cubit.startAgain,
            ),
          ),
        ],
      ),
      if (hasWon) ...[_news(), ..._unlocked()],
    ],
  );
}
