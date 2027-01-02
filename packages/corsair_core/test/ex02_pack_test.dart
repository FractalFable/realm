import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  test('a custom pack joins the built-in cards and names the resource', () {
    final custom = CardPackManifest.parse('''
{"packId": "own", "name": "Own", "version": "1", "resourceLabel": "Mana",
 "imageBaseUrl": "https://example.com/art/",
 "cards": [{"id": "OWN-001", "name": "Card", "type": "event",
   "colors": ["red"], "cost": 1, "imagePath": "1.png"}]}''');
    final catalog = buildDefaultCorsairCatalog(customPack: custom);
    expect(catalog.packIdFor('OWN-001'), 'own');
    expect(catalog.manifest.resourceLabel, 'Mana');
    expect(
      catalog.imageUriFor(catalog.require('OWN-001')),
      Uri.parse('https://example.com/art/1.png'),
    );
    expect(validateDeck(buildEx02StarterDeck(), catalog), isEmpty);
    expect(buildDefaultCorsairCatalog().manifest.resourceLabel, 'Energy');
  });

  final ex02 = buildEx02PackManifest();
  final merged = buildDefaultCorsairCatalog();

  group('EX02 pack manifest & legality', () {
    test('contains 40 unique neutral cards and merges with EX01', () {
      expect(ex02.packId, ex02PackId);
      expect(ex02.cards, hasLength(40));
      final ids = ex02.cards.map((c) => c.id).toSet();
      expect(ids, hasLength(40));

      expect(merged.manifest.cards, hasLength(84 + 40));
      expect(merged.packIdFor('EX01-001'), starterPackId);
      expect(merged.packIdFor('EX02-001'), ex02PackId);
      expect(merged.formatById('standard', now: DateTime.utc(2027))?.packIds, {
        starterPackId,
        ex02PackId,
      });
      expect(merged.formatById('ex02-only', now: DateTime.utc(2027))?.packIds, {
        ex02PackId,
      });
    });

    test('every EX02 card and ability round-trips JSON without Don tokens', () {
      final manifestJson = ex02.toJson();
      final decodedManifest = CardPackManifest.fromJson(manifestJson);
      expect(decodedManifest.cards, hasLength(40));

      for (final card in ex02.cards) {
        final decodedCard = CardDefinition.fromJson(card.toJson());
        expect(decodedCard.id, card.id);
        expect(decodedCard.abilities, hasLength(card.abilities.length));
        for (final ability in card.abilities) {
          final decodedAbility = CardAbility.fromJson(ability.toJson());
          expect(decodedAbility.id, ability.id);
          expect(decodedAbility.trigger, ability.trigger);
          expect(decodedAbility.effects, hasLength(ability.effects.length));
          expect(
            decodedAbility.conditions,
            hasLength(ability.conditions.length),
          );
        }
      }

      final wire = jsonEncode(manifestJson).toLowerCase();
      expect(RegExp(r'\bdon\b').hasMatch(wire), isFalse);
    });

    test('uses all new keywords, effects, and conditions', () {
      final keywords = {for (final c in ex02.cards) ...c.keywords};
      expect(
        keywords,
        containsAll([CardKeyword.evasive, CardKeyword.steadfast]),
      );

      final effectKinds = {
        for (final c in ex02.cards)
          for (final a in c.abilities)
            for (final e in a.effects) e.toJson()['kind'],
      };
      expect(
        effectKinds,
        containsAll([
          'koAll',
          'grantKeyword',
          'returnFromTrash',
          'playFromTrash',
          'drawThenTrash',
        ]),
      );

      final conditionKinds = {
        for (final c in ex02.cards)
          for (final a in c.abilities)
            for (final cond in a.conditions) cond.toJson()['kind'],
      };
      expect(
        conditionKinds,
        containsAll([
          'lifeAtMost',
          'handAtMost',
          'controlsTrait',
          'opponentCharactersAtLeast',
        ]),
      );
    });

    test('EX02 starter deck is legal in merged and ex02-only formats', () {
      final deck = buildEx02StarterDeck();
      expect(deck.mainDeckCount, 50);
      expect(validateDeck(deck, merged), isEmpty);
      expect(
        validateDeck(
          deck,
          merged,
          format: merged.formatById('ex02-only', now: DateTime.utc(2027)),
        ),
        isEmpty,
      );

      final ex01Red = buildStarterDeck(.red);
      expect(
        validateDeck(
          ex01Red,
          merged,
          format: merged.formatById('standard', now: DateTime.utc(2027)),
        ),
        isEmpty,
      );
      expect(
        validateDeck(
          ex01Red,
          merged,
          format: merged.formatById('ex02-only', now: DateTime.utc(2027)),
        ).any((i) => i.code == .cardNotInFormat),
        isTrue,
      );
    });
  });

  group('EX02 bot-vs-bot smoke games', () {
    for (final (name, p1Deck, p2Deck, seed) in [
      ('EX02 vs EX01 Red', buildEx02StarterDeck(), buildStarterDeck(.red), 7),
      ('EX02 vs EX02', buildEx02StarterDeck(), buildEx02StarterDeck(), 42),
    ]) {
      test('runs $name cleanly conserving Energy at 10', () {
        final engine = GameEngine(merged);
        final bot = SoloBot(merged);
        final created = engine.createMatch(
          p1Deck: p1Deck,
          p2Deck: p2Deck,
          seed: seed,
          matchId: 'ex02-smoke-$seed',
        );
        expect(created.isOk, isTrue, reason: '${created.errorOrNull}');
        var state = created.valueOrNull!;

        var steps = 0;
        while (!state.isGameOver && steps < 400) {
          final seat = _nextActor(state);
          final action = bot.chooseAction(state, seat);
          final result = engine.applyAction(state, seat, action);
          expect(
            result.isOk,
            isTrue,
            reason:
                'Bot chose invalid action at step $steps: '
                '${result.errorOrNull}',
          );
          state = result.valueOrNull!;
          expect(state.p1.totalEnergy, GameRules.builtIn.maxEnergy);
          expect(state.p2.totalEnergy, GameRules.builtIn.maxEnergy);
          steps++;
        }

        expect(steps, greaterThan(0));
        expect(state.isGameOver || steps == 400, isTrue);
      });
    }
  });
}

PlayerSeat _nextActor(GameState state) {
  final prompt = state.pendingPrompt;
  if (prompt != null) {
    return prompt.player;
  }
  final battle = state.battle;
  if (battle != null) {
    return battle.defenderSeat;
  }
  return state.activePlayer;
}
