import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/ability_labels.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final words = buildDefaultCorsairCatalog(customPack: lanternPack()).words;

  test('keywords have the names of the game, or the built-in ones', () {
    expect(cardKeywordLabel(.rush, words), 'Swift');
    expect(cardKeywordLabel(.blocker, words), 'Blocker');
    expect(cardKeywordLabel(.rush, const GameWords()), 'Rush');
  });

  test('what Taunt means is right for both players and for several cards', () {
    String? meaning(GameWords words) =>
        cardKeywordMeaning(.drawsAttacks, words);
    expect(cardKeywordLabel(.drawsAttacks, const GameWords()), 'Taunt');
    expect(
      meaning(const GameWords()),
      "On this card's side, only cards with Taunt can be attacked.",
    );
    expect(
      meaning(const GameWords(keywordNames: {.drawsAttacks: 'Decoy'})),
      contains('cards with Decoy can'),
    );
    expect(cardKeywordMeaning(.rush, words), isNull);
  });

  test('the badge of a trigger follows its name', () {
    expect(triggerBadgeLabel(const GameWords()), 'TRG');
    expect(triggerBadgeLabel(const GameWords(trigger: 'Spark')), 'SPA');
    expect(triggerBadgeLabel(const GameWords(trigger: 'Ha')), 'HA');
    expect(triggerBadgeLabel(const GameWords(trigger: 'Go🔥!')), 'GO🔥');
  });

  testWidgets('the copied log has the words of the game', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: 0xFF6B2D5C,
        ),
        home: RealmPage(
          child: ActionLogSheet(
            entries: const [
              GameLogEntry(
                sequence: 1,
                turnNumber: 1,
                actor: .p1,
                type: 'lifeAddedToHand',
                kind: 'life',
                message: 'Took one.',
              ),
            ],
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
            words: words,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_log_copy_button')));
    await tester.pump(const Duration(seconds: 3));
    expect(copied, contains(words.life));
    expect(copied, isNot(contains('Life')));
  });

  test('ability buttons use the words of the game', () {
    String label(AbilityCost cost) => activateMainLabel(
      CardAbility(
        id: 'a',
        trigger: .activateMain,
        costs: [cost],
        effects: const [],
      ),
      card: buildStarterCatalog().require('EX01-002'),
      words: words,
      alreadyUsed: false,
    );
    expect(label(const RestEnergyCost(2)), 'Activate (Rest 2 Oil)');
    expect(label(const TakeLifeCost(1)), 'Activate (Take 1 Wick)');
    for (final (delta, text) in [(-5000, '-5000'), (1000, '+1000')]) {
      expect(
        label(
          CardsCost(
            kind: .modifyPower,
            target: const TargetFilter(owner: .self, zone: .leader),
            count: 1,
            delta: delta,
          ),
        ),
        'Activate ($text Power)',
      );
    }
    expect(label(const TrashFromHandCost(1)), 'Activate (1 Hand to Ashes)');
    expect(
      conditionLabel(const LifeAtMostCondition(2), words: words),
      'Wick <=2',
    );
  });

  test('ability buttons of an upgraded card say where each is from', () {
    CardAbility ability(String id, [List<AbilityCost> costs = const []]) =>
        CardAbility(
          id: id,
          trigger: .activateMain,
          costs: costs,
          effects: const [DrawCardsEffect(1)],
        );
    List<String> labels(
      List<CardAbility> own,
      List<CardUpgrade> upgrades, {
      bool isBrief = false,
    }) {
      final card = upgradedCard(
        CardDefinition(
          id: 'TEST-LEADER',
          name: 'Test Leader',
          type: .leader,
          colors: const {.red},
          power: 5000,
          life: 5,
          abilities: own,
        ),
        upgrades,
      );
      return [
        for (final ability in card.abilitiesFor(.activateMain))
          activateMainLabel(
            ability,
            card: card,
            words: const GameWords(),
            alreadyUsed: false,
            isBrief: isBrief,
          ),
      ];
    }

    final charts = CardUpgrade(
      id: 'charts',
      name: 'Old Charts',
      text: 'Draw.',
      abilities: [
        ability('c', const [RestEnergyCost(2)]),
      ],
    );
    const sharper = CardUpgrade(id: 'power', name: 'Sharper', text: '+1000.');
    final one = [ability('a')];
    final two = [
      ability('a', const [RestEnergyCost(1)]),
      ability('b', const [RestEnergyCost(3)]),
    ];
    expect(labels(one, [charts]), [
      'Leader Effect',
      'Old Charts (Rest 2 Energy)',
    ]);
    expect(labels(one, [charts], isBrief: true), [
      'Leader Effect',
      'Old Charts',
    ]);
    // The cost still tells apart what is from the same place.
    expect(labels(two, [charts], isBrief: true), [
      'Leader Effect (Rest 1 Energy)',
      'Leader Effect (Rest 3 Energy)',
      'Old Charts',
    ]);
    // With nothing to tell apart, or no upgrade that adds one, all is as ever.
    expect(labels(one, [sharper]), ['Activate Main']);
    expect(labels(const [], [charts]), ['Activate (Rest 2 Energy)']);
    expect(labels(two, [sharper], isBrief: true), [
      'Activate (Rest 1 Energy)',
      'Activate (Rest 3 Energy)',
    ]);
  });

  group('the title of a choice says what happens to the cards', () {
    const inHand = TargetFilter(owner: .self, zone: .hand);
    const theirs = TargetFilter(owner: .opponent, zone: .character);
    const both = TargetFilter(owner: .any, zone: .leaderOrCharacter);
    const chosen = TargetFilter(owner: .opponent, zone: .field, chosen: true);

    String title(
      EffectStep effect, {
      int least = 1,
      int most = 1,
      int there = 5,
      GameWords words = const GameWords(),
    }) => targetTitle(
      SelectTargetsPrompt(
        player: .p1,
        sourceInstanceId: 's',
        abilityId: 'a',
        candidateInstanceIds: [for (var i = 0; i < there; i++) '$i'],
        minTargets: least,
        maxTargets: most,
        pendingEffect: effect,
      ),
      words: words,
    );

    test('with the number of cards', () {
      const discard = DrawThenTrashEffect(drawCount: 2, trashCount: 2);
      expect(title(discard, least: 2, most: 2), 'Choose 2 cards to trash');
      expect(title(discard), 'Choose a card to trash');
      const ko = KoTargetEffect(target: theirs);
      expect(title(ko, least: 0), 'Choose a Character to KO');
      expect(title(ko, least: 0, most: 2), 'Choose up to 2 Characters to KO');
      // There are fewer than the effect could take.
      expect(
        title(ko, least: 0, most: 9, there: 3),
        'Choose up to 3 Characters to KO',
      );
      expect(
        title(ko, least: 0, most: 2, there: 1),
        'Choose a Character to KO',
      );
      const pay = PayOrMoreEffect(
        CardsCost(kind: .moveCards, target: inHand, count: 1, to: .trash),
        maxTargets: 4,
      );
      expect(title(pay, most: 4), 'Choose 1 to 4 cards to trash');
    });

    test('for each kind of effect', () {
      MoveCardsEffect move(CardDestination to) =>
          MoveCardsEffect(target: inHand, to: to);
      GrantKeywordEffect grant(CardKeyword keyword, [TargetFilter on = both]) =>
          GrantKeywordEffect(target: on, keyword: keyword, duration: .thisTurn);
      const gift = ModifyPowerEffect(
        target: both,
        delta: 1000,
        duration: .thisTurn,
      );
      for (final (effect, text) in <(EffectStep, String)>[
        (move(.trash), 'a card to trash'),
        (move(.hand), 'a card to return to the hand'),
        (move(.deckTop), 'a card to put on top of the deck'),
        (move(.deckBottom), 'a card to put under the deck'),
        (move(.deckTopOrBottom), 'a card to put into the deck'),
        (move(.deckShuffled), 'a card to shuffle into the deck'),
        (move(.lifeTop), 'a card to put on top of the Life'),
        (move(.lifeBottom), 'a card to put under the Life'),
        (move(.lifeTopOrBottom), 'a card to add to the Life'),
        (
          const BounceToHandEffect(target: theirs),
          'a Character to return to the hand',
        ),
        (
          const BottomDeckEffect(target: theirs),
          'a Character to put under the deck',
        ),
        (const RestTargetEffect(target: theirs), 'a Character to rest'),
        (
          const RestTargetEffect(target: theirs, orEnergy: true),
          'a card to rest',
        ),
        (const SetActiveEffect(target: both), 'a card to make active'),
        (const PlayCardEffect(target: inHand), 'a card to play'),
        (const ActivateEventEffect(target: inHand), 'an Event to use'),
        (const RevealFromHandEffect(target: inHand), 'a card to show'),
        (
          const UseLifeTriggerEffect(target: inHand),
          'a card to use its [Trigger]',
        ),
        (
          const RedirectAttackEffect(target: both),
          'a card to be attacked instead',
        ),
        (gift, 'a card to get +1000 power'),
        (
          const ModifyPowerEffect(
            target: both,
            delta: 0,
            value: 0,
            duration: .thisTurn,
          ),
          'a card to set to 0 power',
        ),
        (
          const ModifyCostEffect(
            target: theirs,
            delta: -2,
            duration: .thisTurn,
          ),
          'a Character to get −2 cost',
        ),
        (
          const SetBasePowerEffect(
            target: both,
            power: 7000,
            duration: .thisTurn,
          ),
          'a card to get 7000 base power',
        ),
        (
          const SwapBasePowerEffect(
            first: both,
            second: both,
            duration: .thisTurn,
          ),
          'a card to swap its base power',
        ),
        (
          const SwapBasePowerEffect(
            first: both,
            second: both,
            duration: .thisTurn,
            firstId: '1',
          ),
          'a card to swap base power with',
        ),
        (grant(.blocker), 'a card to gain [Blocker]'),
        (grant(.cannotAttack, theirs), 'a Character to stop from attacking'),
        (grant(.staysRested, theirs), 'a Character to keep rested'),
        (
          const AttachRestedEnergyEffect(target: both, count: 1),
          'a card to get 1 Energy',
        ),
        (
          const AttachEnergyEffect(target: both, count: 2, upTo: true),
          'a card to get up to 2 Energy',
        ),
        (
          const AttachEnergyEffect(target: both, count: 2, targetId: '1'),
          'a card to take Energy from',
        ),
        (
          WithTargetEffect(
            target: theirs,
            effects: [
              const RestTargetEffect(target: chosen),
              grant(.staysRested, chosen),
              // About other cards than the chosen one.
              const KoTargetEffect(target: theirs),
            ],
          ),
          'a Character to rest and keep rested',
        ),
        (
          const WithTargetEffect(
            target: theirs,
            effects: [
              SetBasePowerEffect(
                target: TargetFilter(owner: .self, zone: .leader),
                power: 0,
                duration: .thisTurn,
                sameAs: chosen,
              ),
            ],
          ),
          'a Character to copy the power of',
        ),
        // Nothing here says what happens to the card.
        (
          const WithTargetEffect(target: both, effects: [DrawCardsEffect(1)]),
          'a card',
        ),
      ]) {
        expect(title(effect), 'Choose $text');
      }
    });

    test('in the words of the game', () {
      expect(
        title(const RestTargetEffect(target: theirs), words: words),
        'Choose an Ally to rest',
      );
      expect(
        title(
          const DrawThenTrashEffect(drawCount: 1, trashCount: 2),
          least: 2,
          most: 2,
          words: words,
        ),
        'Choose 2 cards to put into the Ashes',
      );
      expect(
        title(
          const GrantKeywordEffect(
            target: both,
            keyword: .rush,
            duration: .thisTurn,
          ),
          words: words,
        ),
        'Choose a card to gain [Swift]',
      );
      const ko = KoTargetEffect(target: theirs);
      expect(
        title(ko, words: const GameWords(knockedOut: 'K.O.')),
        'Choose a Character to K.O.',
      );
      expect(
        title(ko, words: const GameWords(knockedOut: 'Defeated')),
        'Choose a Character to get Defeated',
      );
    });
  });
}
