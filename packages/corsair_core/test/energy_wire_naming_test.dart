import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final forbiddenDonPattern = RegExp(
    r'\b[Dd][Oo][Nn]\b|Don[A-Z]|[a-z]Don\b|don[A-Z]',
  );

  void expectNoDonToken(String label, Object? jsonValue) {
    final encoded = jsonEncode(jsonValue);
    final match = forbiddenDonPattern.firstMatch(encoded);
    expect(
      match,
      isNull,
      reason: '$label contains forbidden legacy token "${match?.group(0)}".',
    );
  }

  group('Legacy Don wire decoding', () {
    test('decodes legacy attachDon action and re-encodes as attachEnergy', () {
      final decoded = GameAction.fromJson({
        'kind': 'attachDon',
        'targetInstanceId': 'p1_leader',
        'amount': 2,
      });

      expect(decoded, isA<AttachEnergyAction>());
      final attach = decoded as AttachEnergyAction;
      expect(attach.targetInstanceId, 'p1_leader');
      expect(attach.amount, 2);
      expect(attach.toJson(), {
        'kind': 'attachEnergy',
        'targetInstanceId': 'p1_leader',
        'amount': 2,
      });
    });

    test('decodes legacy ability keys, costs, and effects and re-encodes as Energy', () {
      final target = const TargetFilter(
        owner: .self,
        zone: .character,
      ).toJson();

      final ability = CardAbility.fromJson({
        'id': 'legacy_ability',
        'trigger': 'activateMain',
        'donRequired': 2,
        'costs': [
          {'kind': 'restDon', 'amount': 1},
          {'kind': 'donMinus', 'amount': 1},
        ],
        'effects': [
          {'kind': 'addDon', 'count': 1, 'active': true},
          {'kind': 'attachRestedDon', 'target': target, 'count': 1},
        ],
      });

      expect(ability.energyRequired, 2);
      expect(ability.costs, [
        isA<RestEnergyCost>().having((c) => c.amount, 'amount', 1),
        isA<ReturnEnergyCost>().having((c) => c.amount, 'amount', 1),
      ]);
      expect(ability.effects, [
        isA<AddEnergyEffect>()
            .having((e) => e.count, 'count', 1)
            .having((e) => e.active, 'active', isTrue),
        isA<AttachRestedEnergyEffect>().having((e) => e.count, 'count', 1),
      ]);

      final reencoded = ability.toJson();
      expect(reencoded['energyRequired'], 2);
      expect(reencoded.containsKey('donRequired'), isFalse);
      expectNoDonToken('re-encoded legacy ability', reencoded);
    });

    test(
      'decodes legacy projected state, board fields, phase, and attachedDon',
      () {
        final legacyState = ProjectedGameState.fromJson({
          'matchId': 'legacy-1',
          'turnNumber': 3,
          'firstPlayer': 'p1',
          'activePlayer': 'p1',
          'phase': 'don',
          'viewer': 'p1',
          'p1': {
            'seat': 'p1',
            'leader': {
              'instanceId': 'p1_leader',
              'cardId': 'EX01-001',
              'attachedDon': 2,
            },
            'characters': <Object?>[],
            'activeDon': 3,
            'restedDon': 1,
            'donDeck': 4,
            'trash': <Object?>[],
            'deckCount': 40,
            'handCount': 5,
            'life': <Object?>[],
          },
          'p2': {
            'seat': 'p2',
            'leader': {
              'instanceId': 'p2_leader',
              'cardId': 'EX01-012',
              'attachedDon': 1,
            },
            'characters': <Object?>[],
            'activeDon': 2,
            'restedDon': 0,
            'donDeck': 7,
            'trash': <Object?>[],
            'deckCount': 41,
            'handCount': 5,
            'life': <Object?>[],
          },
          'sequence': 5,
        });

        expect(legacyState.phase, TurnPhase.energy);
        expect(legacyState.p1.activeEnergy, 3);
        expect(legacyState.p1.restedEnergy, 1);
        expect(legacyState.p1.energyDeck, 4);
        expect(legacyState.p1.leader.attachedEnergy, 2);
        expect(legacyState.p2.activeEnergy, 2);
        expect(legacyState.p2.restedEnergy, 0);
        expect(legacyState.p2.energyDeck, 7);
        expect(legacyState.p2.leader.attachedEnergy, 1);

        final reencoded = legacyState.toJson();
        expect(reencoded['phase'], 'energy');
        expectNoDonToken('re-encoded legacy ProjectedGameState', reencoded);
      },
    );

    test(
      'decodes legacy ReplayRecord action and re-encodes as attachEnergy',
      () {
        final record = ReplayRecord.fromJson({
          'matchId': 'legacy-replay',
          'packVersion': '1.0.0',
          'seed': 7,
          'p1Deck': buildStarterDeck(.red).toJson(),
          'p2Deck': buildStarterDeck(.blue).toJson(),
          'actions': [
            {
              'seq': 1,
              'actor': 'p1',
              'action': {
                'kind': 'attachDon',
                'targetInstanceId': 'p1_leader',
                'amount': 1,
              },
            },
          ],
        });

        expect(record.actions.single.action, isA<AttachEnergyAction>());
        expectNoDonToken('re-encoded legacy ReplayRecord', record.toJson());
      },
    );
  });

  group('Zero legacy Don tokens guard', () {
    test('starter manifest, mid-game state, projections, and all actions emit no don tokens', () {
      final manifest = buildStarterPackManifest();
      expectNoDonToken('starter manifest', manifest.toJson());

      final catalog = buildStarterCatalog();
      final engine = GameEngine(catalog);
      final bot = SoloBot(catalog);

      final p1Deck = buildStarterDeck(.red);
      final p2Deck = buildStarterDeck(.purple);
      final created = engine.createMatch(
        matchId: 'guard-match',
        p1Deck: p1Deck,
        p2Deck: p2Deck,
        seed: 42,
      );
      var state = created.valueOrNull!;
      final recordedActions = <ReplayActionEntry>[];

      for (var step = 0; step < 30 && !state.isGameOver; step++) {
        final actor =
            state.pendingPrompt?.player ??
            state.battle?.defenderSeat ??
            state.activePlayer;
        final action = bot.chooseAction(state, actor);
        final next = engine.applyAction(state, actor, action);
        expect(next.isOk, isTrue, reason: '${next.errorOrNull}');
        state = next.valueOrNull!;
        recordedActions.add(
          ReplayActionEntry(seq: state.sequence, actor: actor, action: action),
        );
        if (state.turnNumber >= 4 &&
            state.phase == .main &&
            (state.p1.characters.isNotEmpty ||
                state.p2.characters.isNotEmpty)) {
          break;
        }
      }

      // Encode authoritative mid-game GameState fields.
      Map<String, Object?> encodeBoard(PlayerBoardState b) => {
        'seat': b.seat.name,
        'leader': b.leader.toJson(),
        'characters': [for (final c in b.characters) c.toJson()],
        if (b.stage != null) 'stage': b.stage!.toJson(),
        'activeEnergy': b.activeEnergy,
        'restedEnergy': b.restedEnergy,
        'energyDeck': b.energyDeck,
        'deck': [for (final c in b.deck) c.toJson()],
        'hand': [for (final c in b.hand) c.toJson()],
        'life': [for (final c in b.life) c.toJson()],
        'trash': [for (final c in b.trash) c.toJson()],
      };
      expectNoDonToken('mid-game GameState', {
        'matchId': state.matchId,
        'turnNumber': state.turnNumber,
        'firstPlayer': state.firstPlayer.name,
        'activePlayer': state.activePlayer.name,
        'phase': state.phase.name,
        'p1': encodeBoard(state.p1),
        'p2': encodeBoard(state.p2),
        if (state.battle != null) 'battle': state.battle!.toJson(),
        'powerModifiers': [for (final m in state.powerModifiers) m.toJson()],
        'costModifiers': [for (final m in state.costModifiers) m.toJson()],
        if (state.pendingPrompt != null)
          'pendingPrompt': state.pendingPrompt!.toJson(),
        'log': [for (final entry in state.log) entry.toJson()],
      });

      for (final viewer in ViewerRole.values) {
        expectNoDonToken(
          'projection (${viewer.name})',
          projectGameState(state, viewer).toJson(),
        );
      }

      final replay = ReplayRecord(
        matchId: state.matchId,
        packVersion: manifest.version,
        seed: 42,
        p1Deck: p1Deck,
        p2Deck: p2Deck,
        actions: recordedActions,
      );
      expectNoDonToken('ReplayRecord', replay.toJson());

      final allActions = <GameAction>[
        const ChooseTurnOrderAction(goFirst: true),
        const MulliganAction(keepHand: true),
        const AttachEnergyAction(targetInstanceId: 'p1_leader'),
        const PlayCardAction(handInstanceId: 'p1_0'),
        const ActivateAbilityAction(
          sourceInstanceId: 'p1_leader',
          abilityId: 'ex01_001_main',
        ),
        const DeclareAttackAction(
          attackerInstanceId: 'p1_leader',
          targetInstanceId: 'p2_leader',
        ),
        const DeclareBlockerAction(blockerInstanceId: 'p2_1'),
        const PlayCounterCardAction(handInstanceId: 'p2_2'),
        const PassCounterStepAction(),
        const ResolveLifeTriggerAction(activateTrigger: false),
        SelectTargetsAction(targetInstanceIds: const ['p2_1']),
        const SelectRevealedCardAction(chosenInstanceId: 'p1_3'),
        const EndMainPhaseAction(),
        const ConcedeAction(),
      ];
      for (final action in allActions) {
        expectNoDonToken('GameAction(${action.runtimeType})', action.toJson());
      }

      final allCosts = <AbilityCost>[
        const RestEnergyCost(1),
        const RestSelfCost(),
        const TrashFromHandCost(1),
        const ReturnEnergyCost(1),
        const TrashSelfCost(),
        const TakeLifeCost(1),
      ];
      for (final cost in allCosts) {
        expectNoDonToken('AbilityCost(${cost.runtimeType})', cost.toJson());
      }

      const filter = TargetFilter(owner: .self, zone: .character);
      final allEffects = <EffectStep>[
        const DrawCardsEffect(1),
        const ModifyPowerEffect(
          target: filter,
          delta: 1000,
          duration: .thisTurn,
        ),
        const ModifyCostEffect(target: filter, delta: -1, duration: .thisTurn),
        const KoTargetEffect(target: filter),
        const BounceToHandEffect(target: filter),
        const BottomDeckEffect(target: filter),
        const RestTargetEffect(target: filter),
        const SetActiveEffect(target: filter),
        const AddEnergyEffect(count: 1, active: true),
        const AttachRestedEnergyEffect(target: filter, count: 1),
        const SearchTopDeckEffect(lookCount: 3, filter: filter),
        const TrashTopLifeEffect(targetOwner: .opponent, count: 1),
        const RecoverLifeFromDeckEffect(1),
        const KoAllEffect(target: filter),
        const GrantKeywordEffect(
          target: filter,
          keyword: .evasive,
          duration: .thisTurn,
        ),
        const ReturnFromTrashEffect(target: filter),
        const PlayFromTrashEffect(maxCost: 3),
        const DrawThenTrashEffect(drawCount: 2, trashCount: 1),
      ];
      for (final effect in allEffects) {
        expectNoDonToken('EffectStep(${effect.runtimeType})', effect.toJson());
      }

      for (final phase in TurnPhase.values) {
        expectNoDonToken('TurnPhase.${phase.name}', phase.name);
      }
    });
  });
}
