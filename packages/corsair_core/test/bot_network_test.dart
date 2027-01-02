import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final decks = [buildStarterDeck(.red), buildStarterDeck(.blue)];
  final cards = {
    for (final deck in decks) ...[
      deck.leaderId,
      for (final entry in deck.mainDeck) entry.cardId,
    ],
  };

  /// One whose numbers are all in use.
  BotNetwork random(int seed) {
    final network = BotNetwork.untrained(cards, seed: seed);
    final random = math.Random(seed);
    for (var i = network.layout.valueAt; i < network.values.length; i++) {
      network.values[i] += (random.nextDouble() - .5) * .2;
    }
    return network;
  }

  // The start of each turn, and each choice with what the simple bot does
  // first.
  final turns = <GameState>[];
  final choices = <(GameState, PlayerSeat, List<GameAction>)>[];
  setUpAll(() {
    final engine = GameEngine(catalog);
    final simple = SoloBot(catalog);
    for (var seed = 1; seed <= 3; seed++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: decks[0],
            p2Deck: decks[1],
            seed: simulationSeed(8, seed),
          )
          .valueOrNull!;
      var turn = 1;
      while (!state.isGameOver) {
        if (state.pendingPrompt == null && state.turnNumber > turn) {
          turn = state.turnNumber;
          turns.add(state);
        }
        final seat =
            state.pendingPrompt?.player ??
            state.battle?.defenderSeat ??
            state.activePlayer;
        final legal = engine.legalActions(state, seat);
        final usual = simple.chooseFrom(legal, state, seat);
        final moves = PlanningBot.distinctMoves(state, seat, legal, usual);
        if (moves.length > 1) {
          choices.add((state, seat, moves));
        }
        state = engine.applyAction(state, seat, usual).valueOrNull!;
      }
    }
  });

  Float64List scoresOf(
    BotNetwork network,
    GameState state,
    PlayerSeat seat,
    List<GameAction> moves,
  ) {
    final input = NetworkInput(network, catalog)
      ..readState(state, seat, seesAll: false)
      ..readMoves(state, seat, moves, moves.first);
    return (NetworkRun(network)..readState(input)).scoresOf(input);
  }

  double leadOf(BotNetwork network, GameState state) {
    final input = NetworkInput(network, catalog)
      ..readState(state, state.activePlayer, seesAll: true);
    return (NetworkRun(network)..readState(input)).leadOf(input);
  }

  test('starts with what the simple bot would do', () {
    final network = BotNetwork.untrained(cards);

    for (final (state, seat, moves) in choices) {
      final scores = scoresOf(network, state, seat, moves);
      expect(scores.skip(1), everyElement(lessThan(scores.first)));
    }
  });

  test('survives being written and read', () {
    final network = random(3);

    final read = PlanningWeights.fromJson(
      jsonDecode(jsonEncode(PlanningWeights(network: network).toJson()))
          as Map<String, Object?>,
    ).network!;

    expect(read.cards, network.cards);
    for (final state in turns) {
      expect(leadOf(read, state), closeTo(leadOf(network, state), .01));
    }
  });

  test(
    'a network that nobody changes any more says the same to the last bit',
    () {
      final network = random(4);
      // Some features weigh nothing, and some sums end below 0.
      network.values.fillRange(
        network.layout.hiddenAt,
        network.layout.hiddenAt + 200,
        -.3,
      );
      final plain = NetworkRun(network);
      final fixed = NetworkRun(network, isFixed: true);

      for (final (state, seat, moves) in choices) {
        final input = NetworkInput(network, catalog)
          ..readState(state, seat, seesAll: true)
          ..readMoves(state, seat, moves, moves.first);
        plain.readState(input);
        fixed.readState(input);
        expect(fixed.firstSums, plain.firstSums);
        expect(fixed.secondSums, plain.secondSums);
        expect(fixed.leadOf(input), plain.leadOf(input));
        expect(fixed.scoresOf(input), plain.scoresOf(input));
      }
      expect(plain.secondSums, contains(0));
    },
  );

  for (final (first, second) in [(20, 12), (16, 8), (64, 40)]) {
    test('a network with layers of $first and $second can be used as well', () {
      final network = BotNetwork.untrained(cards, first: first, second: second);
      final (state, seat, moves) = choices.first;
      final input = NetworkInput(network, catalog)
        ..readState(state, seat, seesAll: false)
        ..readMoves(state, seat, moves, moves.first);

      final scores = [
        for (final isFixed in [false, true])
          (NetworkRun(
            network,
            isFixed: isFixed,
          )..readState(input)).scoresOf(input),
      ];

      expect(scores.last, scores.first);
    });
  }

  test('refuses a damaged file', () {
    final json = random(3).toJson();
    for (final broken in [
      {...json, 'values': 'AAAA'},
      {...json, 'values': '!'},
      {...json, 'version': 99},
      {
        ...json,
        'cards': [cards.first, ...cards.skip(2), cards.first],
      },
      {
        ...json,
        'sizes': [0, 1, 1, 1, 1, 1, 1],
      },
      {
        ...json,
        'sizes': [1, 1],
      },
      {...json, 'cards': cards.skip(1).toList()},
    ]) {
      expect(() => BotNetwork.fromJson(broken), throwsArgumentError);
    }
  });

  group('packed for a device that only plays,', () {
    final facts = {
      for (final id in cards)
        for (final fact in factsOf(catalog.require(id)))
          BotNetwork.nameOfFact(fact),
    };
    final start = BotNetwork.untrained([...cards, ...facts], seed: 4);

    /// Has learned something about every second row, each of another size.
    BotNetwork trained() {
      final network = start.copy();
      final random = math.Random(4);
      final widths = network.layout.rowWidths;
      for (final (part, (from, to)) in network.layout.parts.indexed) {
        final width = widths[part] ?? 1;
        for (var at = from; at < to; at += 2 * width) {
          final size = math.pow(10, -3 * random.nextDouble());
          for (var i = at; i < at + width; i++) {
            network.values[i] = (random.nextDouble() - .5) * size;
          }
        }
      }
      return network;
    }

    test('it keeps each number to the nearest of 8 bits', () {
      final network = trained();
      final packed = network.packed();
      final widths = network.layout.rowWidths;
      for (final (part, (from, to)) in network.layout.parts.indexed) {
        final width = widths[part] ?? to - from;
        for (var at = from; at < to; at += width) {
          var most = .0;
          for (var i = at; i < at + width; i++) {
            most = math.max(most, network.values[i].abs());
          }
          // Half a step, which is up to an eighth of an octave too big.
          final off = widths[part] == null
              ? most / 32767
              : .5 * 1.1 * most / 127 + 1e-6;
          for (var i = at; i < at + width; i++) {
            expect(packed.values[i], closeTo(network.values[i], off));
          }
        }
      }
    });

    test('it loses the rows that the training never touched', () {
      final packed = trained().packed(start: start);
      final layout = packed.layout;
      for (final (part, (from, to)) in layout.parts.indexed) {
        final width = layout.rowWidths[part];
        if (width == null) continue;
        for (var row = 0; row < (to - from) ~/ width; row++) {
          final numbers = packed.values.skip(from + row * width).take(width);
          expect(
            numbers.every((x) => x == 0),
            row.isOdd,
            reason: '$row of $part',
          );
        }
      }
      expect(
        () => trained().packed(start: BotNetwork.untrained(cards)),
        throwsArgumentError,
      );
    });

    test('a file holds the same, in a quarter of the size', () {
      final network = trained();
      final packed = network.packed(start: start);
      final text = packed.jsonPieces.join();
      expect(jsonDecode(text), packed.toJson());
      final read = BotNetwork.fromJson(jsonDecode(text));
      expect(read.values, packed.values);
      expect(read.jsonPieces.join(), text);
      final whole = network.jsonPieces.join();
      String numbers(String text) => text.substring(text.indexOf('"sizes"'));
      expect(numbers(text).length, lessThan(.32 * numbers(whole).length));
    });

    test('a file can be without any rows', () {
      final json = start.packed(start: start).toJson();
      expect(json['rows'], '');
      final read = BotNetwork.fromJson(json);
      expect(read.toJson(), json);
      expect(read.values.take(1000), everyElement(0));
    });

    test(
      'it plays without its whole size in the memory, also without facts',
      () {
        final network = random(3);
        final packed = network.packed();
        expect(packed.needsCards, isTrue);
        expect(network.needsCards, isFalse);
        final bot = PlanningBot(
          catalog,
          effort: const PlanningEffort(guesses: 1, moves: 2),
          weights: PlanningWeights(network: packed),
        );
        final (state, seat, _) = choices.firstWhere(
          (choice) => choice.$1.pendingPrompt == null,
        );
        bot.decide(state, seat);
        expect(packed.isUnpacked, isFalse);
        expect(packed.values, isNotEmpty);
        expect(packed.isUnpacked, isTrue);
      },
    );

    test('it plays like one with the same numbers', () {
      final packed = trained().packed(start: start);
      final whole = BotNetwork.of(
        packed.cards,
        Float32List.fromList(packed.values),
      );
      final some = cards.take(9);
      final ready = packed.forCards(catalog, some);
      final same = whole.forCards(catalog, some);
      for (final (i, number) in ready.values.indexed) {
        expect(number, closeTo(same.values[i], 1e-5));
      }
      PlanningWeights bot(BotNetwork network) =>
          PlanningWeights(network: network, judge: network, isFree: true);
      final read = PlanningWeights.fromJson(
        (jsonDecode(bot(packed).jsonPieces.join()) as Map).cast(),
      );
      expect(jsonDecode(bot(packed).jsonPieces.join()), bot(packed).toJson());
      PlanningBot player(PlanningWeights weights) => PlanningBot(
        catalog,
        weights: weights,
        effort: const PlanningEffort(guesses: 2, moves: 3),
      );
      final small = player(read);
      final big = player(bot(whole));
      for (final (state, seat, _) in choices.take(20)) {
        if (state.pendingPrompt is ChooseTurnOrderPrompt) continue;
        expect(
          small.decide(state, seat).action.toJson(),
          big.decide(state, seat).action.toJson(),
        );
      }
    });

    test('nobody can train it, but a copy', () {
      final packed = trained().packed();
      expect(() => packed.values[0] = 1, throwsUnsupportedError);
      final copy = packed.copy()..values[0] = 1;
      expect(copy.values[0], 1);
      expect(packed.values[0], isNot(1));
    });

    test('a damaged file is refused', () {
      final json = trained().packed().toJson();
      for (final broken in [
        {...json, 'version': 3},
        {...json, 'rows': ''},
        {...json, 'rows': 'AAAA'},
        {...json, 'rows': '!'},
        {...json, 'rowSizes': 'AAAA'},
        {...json, 'values': 'AAAA'},
        {...json}..remove('values'),
        {...json}..remove('rowSizes'),
        {
          ...json,
          'sizes': [1, 1],
        },
        {
          ...json,
          'sizes': [0, 1, 1, 1, 1, 1, 1],
        },
        {...json, 'cards': (json['cards']! as List).skip(1).toList()},
      ]) {
        expect(() => BotNetwork.fromJson(broken), throwsArgumentError);
      }
    });
  });

  test('reads a bot from before it had all of its inputs', () {
    final ids = [...cards]..sort();
    final layout = NetworkLayout(ids.length);
    const before = (
      zones: 15,
      situations: 18,
      moves: 68,
      roles: 15,
      mixes: false,
    );
    final parts = layout.partsOf(before);
    // Each number says where it was.
    final values = Int16List(parts.last.$2);
    for (var i = 0; i < values.length; i++) {
      values[i] = i % 30011 + 1;
    }
    final read = BotNetwork.fromJson({
      'version': 1,
      'cards': ids,
      'sizes': [for (final _ in parts) 1],
      'values': base64Encode(Uint8List.sublistView(values)),
    });
    void same(int at, int old, int count, String what) => expect(
      read.values.sublist(at, at + count),
      [for (var i = 0; i < count; i++) (old + i) % 30011 + 1],
      reason: what,
    );
    final NetworkLayout(:first, :second) = layout;
    final last = ids.length - 1;
    final row = layout.cardRow(.attacked, last);
    same(row, row, first, 'a card in a zone');
    same(
      layout.cardRow(.waiting, last),
      layout.cardRow(.play, last),
      first,
      'one that cannot attack yet starts as any other in play',
    );
    final [_, (denseAt, _), (hiddenAt, _), (valueAt, _), (moveAt, _)] = parts;
    final inputs = (hiddenAt - denseAt) ~/ first;
    same(layout.denseAt, denseAt, inputs * first, 'inputs');
    same(layout.hiddenAt, hiddenAt, valueAt - hiddenAt, 'the second layer');
    same(layout.valueAt, valueAt, second + inputs, 'the value');
    same(layout.moveAt, moveAt, before.moves * (second + 1), 'moves');
    same(
      layout.moveRow(NetworkLayout.moveCard(.bottom, last)),
      parts.last.$2 - (second + 1),
      second + 1,
      'what a move does with a card',
    );
    final more = NetworkLayout.dense - inputs;
    for (final feature in <MoveFeature>[.returnActive, .returnRested]) {
      same(
        layout.moveRow(feature.index),
        moveAt + MoveFeature.chooseTheirs.index * (second + 1),
        second + 1,
        'returned Energy was like any choice that is not an own card',
      );
    }
    for (final (at, count) in [
      (layout.denseAt + inputs * first, more * first),
      (layout.valueAt + second + inputs, more),
      (
        layout.moveRow(before.moves),
        (MoveFeature.returnActive.index - before.moves) * (second + 1),
      ),
      (
        layout.moveRow(MoveFeature.option5.index),
        (MoveFeature.values.length - MoveFeature.option5.index) * (second + 1),
      ),
      (
        layout.moveRow(NetworkLayout.moveCard(.option2, last)),
        (CardRole.values.length - before.roles) * (second + 1),
      ),
    ]) {
      expect(read.values.sublist(at, at + count), everyElement(0));
      expect(count, greaterThan(0));
    }
  });

  test('reads version 2, and can learn how the parts of a move mix', () {
    final now = random(6);
    final ids = now.cards;
    final layout = now.layout;
    const before = (
      zones: 16,
      situations: 23,
      moves: 77,
      roles: 15,
      mixes: false,
    );
    final parts = layout.partsOf(before);
    final read = BotNetwork.fromJson({
      'version': 2,
      'cards': ids,
      'sizes': [for (final _ in parts) 1e-4],
      'values': base64Encode(
        Uint8List.sublistView(
          Int16List.fromList([
            for (var i = 0; i < parts.last.$2; i++) i * 7919 % 2003 - 1000,
          ]),
        ),
      ),
    });
    List<double> part(int from, int to) => read.values.sublist(from, to);
    // It has no say before it has learned something, but could not learn from
    // zeros.
    expect(part(layout.topAt, layout.length), everyElement(0));
    expect(
      part(layout.mixAt, layout.topAt).where((e) => e == 0).length,
      lessThan(10),
    );

    // With it, what a move is worth is more than the sum of its parts.
    final (state, seat, moves) = choices.firstWhere((c) => c.$3.length > 2);
    final plain = scoresOf(read, state, seat, moves);
    final input = NetworkInput(read, catalog)
      ..readState(state, seat, seesAll: false)
      ..readMoves(state, seat, moves, moves.first);
    final run = NetworkRun(read)..readState(input);
    final top = layout.topAt + 3;
    read.values[top] = 1;
    final mixed = scoresOf(read, state, seat, moves);
    for (var m = 0; m < moves.length; m++) {
      var sum = run.secondSums[3];
      for (var f = input.moveStarts[m]; f < input.moveStarts[m + 1]; f++) {
        final row = layout.mixRow(input.moveFeatures[f]);
        sum += input.moveAmounts[f] * read.values[row + 3];
      }
      expect(mixed[m] - plain[m], closeTo(math.max(0, sum), 1e-6));
    }
  });

  test('reads version 3 and plays the same', () {
    final now = random(7);
    final layout = now.layout;
    const before = (
      zones: 16,
      situations: 23,
      moves: 81,
      roles: 19,
      mixes: true,
    );
    final parts = layout.partsOf(before);
    final [(_, denseAt), (_, hiddenAt), (_, valueAt), (_, moveAt), _, _, _] =
        parts;
    final NetworkLayout(:first, :second) = layout;
    final inputs = (hiddenAt - denseAt) ~/ first;
    // Where the numbers of today's inputs were, in the same order.
    final was = [
      for (final (from, count) in [
        (0, denseAt),
        (layout.denseAt, inputs * first),
        (layout.hiddenAt, valueAt - hiddenAt),
        (layout.valueAt, second + inputs),
        (layout.moveAt, parts.last.$2 - moveAt),
      ])
        for (var i = 0; i < count; i++) from + i,
    ];
    final kept = was.toSet();
    final size = now.values.fold<double>(
      0,
      (most, x) => math.max(most, x.abs()),
    );
    final step = size / 32767;
    final old = Int16List.fromList([
      for (final i in was) (now.values[i] / step).round(),
    ]);
    final read = BotNetwork.fromJson({
      'version': 3,
      'cards': now.cards,
      'sizes': [for (final _ in parts) step],
      'values': base64Encode(Uint8List.sublistView(old)),
    });

    expect(old, hasLength(parts.last.$2));
    for (var i = 0; i < layout.length; i++) {
      expect(
        read.values[i],
        kept.contains(i) ? closeTo(now.values[i], step) : 0,
        reason: '$i',
      );
    }
  });

  group('sees', () {
    final match = SmallMatch([
      card(
        'KING',
        ability: {'trigger': 'activateMain', 'oncePerTurn': true},
        effects: drawOne,
        more: {'type': 'leader', 'life': 4, 'cost': null},
      ),
      card(
        'SHIELD',
        ability: {'trigger': 'counter'},
        effects: [
          {
            'kind': 'modifyPower',
            'target': at('leaderOrCharacter'),
            'delta': 2000,
            'duration': 'thisBattle',
          },
        ],
        more: {'type': 'event', 'cost': 0, 'power': null},
      ),
      card(
        'CREST',
        ability: {'trigger': 'counter'},
        effects: [
          {
            'kind': 'modifyPower',
            'target': at('leaderOrCharacter', 'self', {
              'names': ['PLAIN'],
            }),
            'delta': 2000,
            'duration': 'thisBattle',
          },
        ],
        more: {'type': 'event', 'cost': 0, 'power': null},
      ),
      card(
        'GIVER',
        effects: [
          {'kind': 'attachRestedEnergy', 'target': at('character'), 'count': 1},
        ],
        more: {'counter': 1000},
      ),
      card(
        'PAYER',
        effects: [
          {'kind': 'returnEnergy', 'amount': 1},
        ],
      ),
      card(
        'HASTY',
        more: {
          'keywords': ['rushCharacters'],
        },
      ),
      card(
        'BAIT',
        more: {
          'keywords': ['drawsAttacks'],
        },
      ),
    ]);
    final network = BotNetwork.untrained(['KING', 'PLAIN', 'SHIELD', 'GIVER']);
    NetworkInput read(GameState state, [PlayerSeat seat = .p1]) =>
        NetworkInput(network, match.catalog)
          ..readState(state, seat, seesAll: false);
    double situation(NetworkInput input, SituationFeature feature) =>
        input.dense[2 * PositionFeature.values.length + feature.index];
    Map<MoveFeature, double> move(
      GameState state,
      GameAction action, [
      PlayerSeat seat = .p1,
    ]) {
      final input = read(state, seat)
        ..readMoves(state, seat, [action], const EndMainPhaseAction());
      return {
        for (final (i, feature) in input.moveFeatures.indexed)
          if (feature < MoveFeature.values.length)
            MoveFeature.values[feature]: input.moveAmounts[i],
      };
    }

    /// All that the network knows of [action].
    List<String> whole(GameState state, GameAction action) {
      final input = read(state)..readMoves(state, .p1, [action], null);
      return [
        for (final (i, feature) in input.moveFeatures.indexed)
          '$feature ${input.moveAmounts[i]}',
      ]..sort();
    }

    test('which Energy it returns', () {
      final state = match.use(match.state(mine: ['PAYER']), 'payer');
      SelectTargetsAction back(String id) =>
          SelectTargetsAction(targetInstanceIds: [id]);
      expect(move(state, back(ReturnEnergyEffect.active)), {
        MoveFeature.returnActive: 1,
      });
      expect(move(state, back(ReturnEnergyEffect.rested)), {
        MoveFeature.returnRested: 1,
      });
    });

    test('each option of a card, and how many it takes', () {
      final asked = match.state().copyWith(
        pendingPrompt: ChooseOptionPrompt(
          player: .p1,
          controller: .p1,
          sourceInstanceId: 'p1_leader',
          abilityId: 'a',
          labels: [for (var i = 5; i >= 0; i--) '$i'],
          howMany: true,
          targetId: 'p1_leader',
        ),
      );
      final seen = {
        for (var i = 0; i < 6; i++) whole(asked, ChooseOptionAction(i)).join(),
      };
      expect(seen, hasLength(6));
      expect(move(asked, const ChooseOptionAction(2))[MoveFeature.howMany], 1);
      // A role of its own, because older bots know the others.
      final king = NetworkLayout.moveCard(.gets, network.placeOf('KING')!);
      final given = asked.copyWith(p1: match.state(leader: 'KING').p1);
      expect(whole(given, const ChooseOptionAction(2)), contains('$king 1.0'));
      expect(
        whole(given, const ChooseOptionAction(5)),
        isNot(contains('$king 1.0')),
      );
    });

    test('whether the ability of the Leader is used up', () {
      final ready = match.state(leader: 'KING');
      expect(situation(read(ready), .leaderAbility), 1);
      expect(situation(read(ready), .energyDeck), 1);
      expect(situation(read(ready), .restedEnergy), closeTo(.4, 1e-9));
      final used = match.use(ready, 'p1_leader');
      expect(situation(read(used), .leaderAbility), 0);
      expect(
        move(
          ready,
          const ActivateAbilityAction(
            sourceInstanceId: 'p1_leader',
            abilityId: 'a',
          ),
        ),
        allOf(
          containsPair(MoveFeature.activateLeader, 1),
          containsPair(MoveFeature.activateWithEnergyDeck, 1),
        ),
      );
    });

    test('which Characters cannot attack yet', () {
      final state = match.changed(
        match.state(mine: ['GIVER', 'PLAIN', 'PLAIN']),
        'plain2',
        (card) => card.copyWith(turnPlayed: 5),
      );
      final input = read(state);
      final rows = input.rows.sublist(0, input.rowCount);
      final place = network.placeOf('PLAIN')!;
      expect(rows, contains(network.layout.cardRow(.play, place)));
      expect(rows, contains(network.layout.cardRow(.waiting, place)));

      final asked = match.use(state, 'giver');
      Map<MoveFeature, double> give(String id) =>
          move(asked, SelectTargetsAction(targetInstanceIds: [id]));
      expect(give('plain'), contains(MoveFeature.chosenFights));
      expect(give('plain'), isNot(contains(MoveFeature.chosenIdle)));
      expect(give('plain2'), contains(MoveFeature.chosenIdle));
      expect(give('plain2'), isNot(contains(MoveFeature.chosenFights)));
    });

    test('what the opponent has shown of their hand', () {
      final hidden = match.state(theirHand: ['GIVER', 'GIVER', 'PLAIN']);
      final board = hidden.p2;
      final shown = hidden.withBoard(
        .p2,
        board.withShown([board.hand.first, board.hand.last]),
      );
      List<int> rows(GameState state, {bool seesAll = false}) {
        final input = NetworkInput(network, match.catalog)
          ..readState(state, .p1, seesAll: seesAll);
        return input.rows.sublist(0, input.rowCount);
      }

      int row(String id) =>
          network.layout.cardRow(.theirShown, network.placeOf(id)!);
      expect(rows(hidden), isNot(contains(row('GIVER'))));
      expect(rows(shown), hasLength(rows(hidden).length + 2));
      expect(rows(shown), containsAll([row('GIVER'), row('PLAIN')]));
      // It has those in another place when it sees the whole hand.
      expect(rows(shown, seesAll: true), rows(hidden, seesAll: true));
      expect(situation(read(hidden), .theirShown), 0);
      expect(situation(read(shown), .theirShown), closeTo(.4, 1e-9));
      expect(situation(read(shown), .theirShownCounter), closeTo(.2, 1e-9));
      // Its player knows the hand anyway.
      expect(situation(read(shown, .p2), .theirShown), 0);
    });

    test('how strong each attack is that can still come', () {
      List<double> coming(GameState state, [PlayerSeat seat = .p1]) => [
        for (var i = 0; i < 7; i++)
          situation(
            read(state, seat),
            SituationFeature.values[SituationFeature.comingBehind.index + i],
          ),
      ];
      final plain = match.state(mine: ['PLAIN', 'PLAIN', 'GIVER']);
      final state = match.changed(
        match.rested(plain, 'giver'),
        'plain',
        (card) => card.copyWith(attachedEnergy: 2),
      );
      // The Leader, one with 2000 more, and one that is as strong as before.
      expect(coming(state), [0, 1, 0, .5, 0, 0, 0]);
      final attacked = match.attack(state, 'plain', 'p2_leader');
      expect(coming(attacked, .p2), [0, 1, 0, 0, 0, 0, 0]);
      final strong = match.changed(
        plain,
        'plain2',
        (card) => card.copyWith(attachedEnergy: 9),
      );
      expect(coming(strong), [0, 1.5, 0, 0, 0, 0, .5]);
      // One that may only attack Characters this turn, and then the next one.
      final hasty = match.state(mine: ['HASTY']);
      final played = match.changed(
        hasty,
        'hasty',
        (card) => card.copyWith(turnPlayed: hasty.turnNumber),
      );
      expect(coming(hasty), [0, 1, 0, 0, 0, 0, 0]);
      expect(coming(played), [0, .5, 0, 0, 0, 0, 0]);
      double ready(GameState state) =>
          situation(read(state), SituationFeature.readyAttackers);
      expect(ready(played), ready(hasty));
      // None of them if a Character draws all attacks.
      final baited = match.state(mine: ['PLAIN'], theirs: ['BAIT']);
      expect(coming(baited), [0, 0, 0, 0, 0, 0, 0]);
    });

    test('whether a Counter Event stops the attack', () {
      GameState attacked(GameState state) {
        final next = match.attack(state, 'p1_leader', 'p2_leader');
        return next.battle!.step == .block
            ? match.act(next, const DeclareBlockerAction())
            : next;
      }

      final state = match.state(theirHand: ['SHIELD']);
      const shield = PlayCounterCardAction(handInstanceId: 'h_shield');
      final weak = move(attacked(state), shield, .p2);
      expect(weak[MoveFeature.eventAmount], 2);
      expect(weak, contains(MoveFeature.eventStops));
      final other = move(
        attacked(match.state(theirHand: ['CREST'])),
        const PlayCounterCardAction(handInstanceId: 'h_crest'),
        .p2,
      );
      expect(other[MoveFeature.eventAmount], 0);
      expect(other, isNot(contains(MoveFeature.eventStops)));
      final strong = match.changed(
        state,
        'p1_leader',
        (card) => card.copyWith(attachedEnergy: 2),
      );
      expect(
        move(attacked(strong), shield, .p2),
        isNot(contains(MoveFeature.eventStops)),
      );
    });
  });

  test('is not written if a number got lost', () {
    final network = random(3);
    network.values[5] = double.nan;

    expect(network.toJson, throwsStateError);
  });

  test('thinks the same after it got to know more cards', () {
    final network = random(3);
    final more = network.knowing(['AAA-001', 'ZZZ-001']);

    expect(more.cards.length, network.cards.length + 2);
    for (final state in turns) {
      expect(leadOf(more, state), closeTo(leadOf(network, state), 1e-6));
    }
    for (final (state, seat, moves) in choices) {
      final before = scoresOf(network, state, seat, moves);
      final after = scoresOf(more, state, seat, moves);
      for (var i = 0; i < before.length; i++) {
        expect(after[i], closeTo(before[i], 1e-6));
      }
    }
  });

  test('scores moves without the cards that the other player hides', () {
    final network = random(3);

    for (final (state, seat, moves) in choices) {
      final other = state.boardOf(seat.opponent);
      final shown = [...other.shownInHand];
      final hidden = state.withBoard(
        seat.opponent,
        other.copyWith(
          hand: [
            for (final card in other.hand)
              if (shown.remove(card.cardId))
                card
              else
                CardInstance(
                  instanceId: card.instanceId,
                  cardId: decks[0].mainDeck.first.cardId,
                ),
          ],
          shownInHand: other.shownInHand,
        ),
      );
      expect(
        scoresOf(network, hidden, seat, moves),
        scoresOf(network, state, seat, moves),
      );
    }
  });

  test('guides a bot that plays legal moves, always the same', () {
    final engine = GameEngine(catalog);
    final bot = PlanningBot(
      catalog,
      effort: const PlanningEffort(guesses: 2, moves: 4),
      weights: PlanningWeights(network: random(3)),
    );
    final simple = SoloBot(catalog);
    for (final (state, seat, _) in choices.take(40)) {
      if (state.pendingPrompt is ChooseTurnOrderPrompt) {
        continue;
      }
      final planned = bot.decide(state, seat);

      final legal = engine.legalActions(state, seat);
      final useful = simple.withoutWaste(legal, state, seat);
      final tried =
          state.pendingPrompt == null &&
              state.battle == null &&
              simple.chooseLethal(state, seat, useful) != null
          ? 1
          : PlanningBot.distinctMoves(
              state,
              seat,
              useful,
              simple.chooseFrom(useful, state, seat),
            ).length;
      expect(planned.moves, hasLength(math.min(4, tried)));
      expect(planned.scores.first, planned.scores.reduce(math.max));
      expect(
        engine.applyAction(state, seat, planned.action).valueOrNull,
        isNotNull,
      );
      expect(bot.chooseAction(state, seat).toJson(), planned.action.toJson());
    }
  });

  test('can leave judging the table to a second one', () {
    PlanningBot botOf(PlanningWeights weights) => PlanningBot(
      catalog,
      effort: const PlanningEffort(guesses: 1, moves: 4),
      weights: PlanningWeights.fromJson(
        jsonDecode(jsonEncode(weights.toJson())) as Map<String, Object?>,
      ),
    );
    final alone = botOf(PlanningWeights(network: random(3)));
    final same = botOf(PlanningWeights(network: random(3), judge: random(3)));
    final other = botOf(PlanningWeights(network: random(3), judge: random(4)));
    var judged = 0;
    for (final (state, seat, _) in choices.take(40)) {
      final planned = alone.decide(state, seat);
      final again = same.decide(state, seat);
      expect(again.action.toJson(), planned.action.toJson());
      expect(again.chances, planned.chances);

      final others = other.decide(state, seat);
      Set<String> namesOf(PlannedMove move) => {
        for (final move in move.moves) jsonEncode(move.toJson()),
      };
      expect(namesOf(others), namesOf(planned));
      if (others.chances.toString() != planned.chances.toString()) {
        judged++;
      }
    }
    expect(judged, greaterThan(20));
  });

  group('a second network that judges', () {
    const effort = PlanningEffort(guesses: 1, moves: 4);

    test('has no say in the moves of its look ahead', () {
      final judge = random(4);
      final twin = judge.copy();
      final values = twin.values;
      for (var i = twin.layout.moveAt; i < values.length; i++) {
        values[i] = -3 * values[i];
      }
      final bots = [
        for (final judge in [judge, twin])
          PlanningBot(
            catalog,
            effort: effort,
            weights: PlanningWeights(network: random(3), judge: judge),
          ),
      ];
      for (final (state, seat, moves) in choices.take(40)) {
        // They would like other moves, if anyone asked them.
        expect(
          scoresOf(judge, state, seat, moves),
          isNot(scoresOf(twin, state, seat, moves)),
        );
        final [one, two] = [for (final bot in bots) bot.decide(state, seat)];
        expect(two.action.toJson(), one.action.toJson());
        expect(two.chances, one.chances);
      }
    });

    test('works for a bot that finds its moves by rules', () {
      final rules = PlanningBot(catalog, effort: effort);
      final judged = PlanningBot(
        catalog,
        effort: effort,
        weights: PlanningWeights(judge: random(4)),
      );
      var differs = 0;
      for (final (state, seat, _) in choices.take(40)) {
        final usual = rules.decide(state, seat);
        final other = judged.decide(state, seat);
        expect(
          {for (final move in other.moves) jsonEncode(move.toJson())},
          {for (final move in usual.moves) jsonEncode(move.toJson())},
        );
        if (other.chances.toString() != usual.chances.toString()) {
          differs++;
        }
      }
      expect(differs, greaterThan(20));
    });
  });

  test('gets bigger without playing differently', () {
    final network = random(5);
    final big = network.widened(first: 64, second: 40);
    final json = jsonDecode(jsonEncode(big.toJson()));
    final read = BotNetwork.fromJson(json);

    expect(network.toJson(), isNot(contains('layers')));
    expect((read.layout.first, read.layout.second), (64, 40));
    for (final (state, seat, moves) in choices.take(40)) {
      final before = scoresOf(network, state, seat, moves);
      final after = scoresOf(big, state, seat, moves);
      final again = scoresOf(read, state, seat, moves);
      for (var i = 0; i < before.length; i++) {
        expect(after[i], closeTo(before[i], 1e-4));
        expect(again[i], closeTo(before[i], .01));
      }
    }
    for (final state in turns) {
      expect(leadOf(big, state), closeTo(leadOf(network, state), 1e-4));
    }
    expect(() => big.widened(first: 48, second: 40), throwsArgumentError);
    for (final layers in [
      [64],
      [64, 0],
      [48, 40],
      [64, 5000],
      ['64', 40],
    ]) {
      expect(
        () => BotNetwork.fromJson({...big.toJson(), 'layers': layers}),
        throwsArgumentError,
      );
    }
  });

  group('knows what cards do', () {
    final match = SmallMatch([
      card('ONE', effects: drawOne),
      card('TWIN', effects: drawOne),
      card('OTHER', more: {'power': 9000}),
    ]);
    final catalog = match.catalog;
    final draws = factsOf(catalog.require('ONE'));

    test('from what is printed on them', () {
      expect(draws, containsAll(['type character', 'cost 3', 'power 5']));
      expect(draws, contains('activateMain draw'));
      expect(factsOf(catalog.require('TWIN')), draws);
      expect(factsOf(catalog.require('OTHER')), isNot(draws));
      expect(commonFactsOf(catalog, cards: 3), contains('cost 3'));
      expect(commonFactsOf(catalog, cards: 3), isNot(contains('power 9')));
    });

    test('also of a card that it never had', () {
      final network = BotNetwork.untrained({
        'ONE',
        for (final fact in commonFactsOf(catalog, cards: 1))
          BotNetwork.nameOfFact(fact),
      }, seed: 2);
      expect(network.knowsFacts, isTrue);
      final ready = network.forCards(catalog, ['TWIN', 'ONE', 'OTHER']);
      expect(ready.cards, ['ONE', 'OTHER', 'TWIN']);
      expect(ready.knowsFacts, isFalse);
      final NetworkLayout(:cardRow, :first) = ready.layout;
      double sum(String id) => [
        for (final place in network.placesOf(catalog, id))
          network.values[network.layout.cardRow(.play, place)],
      ].fold(0, (sum, e) => sum + e);
      for (final (i, id) in ready.cards.indexed) {
        expect(ready.values[cardRow(.play, i)], closeTo(sum(id), 1e-5));
      }
      List<double> row(int i) =>
          ready.values.sublist(cardRow(.play, i), cardRow(.play, i) + first);
      expect(row(2), isNot(row(1)));
      expect(row(2).any((e) => e != 0), isTrue);
    });

    test('that nobody sees except in a search', () {
      final network = BotNetwork.untrained([
        for (final fact in commonFactsOf(catalog, cards: 1))
          BotNetwork.nameOfFact(fact),
      ], seed: 2);
      final layout = network.layout;
      for (var i = layout.valueAt; i < layout.length; i++) {
        network.values[i] = i % 7 / 7 - .4;
      }
      PlanningBot bot() => PlanningBot(
        catalog,
        effort: const PlanningEffort(guesses: 1, moves: 9),
        weights: PlanningWeights(network: network, isFree: true),
      );
      final found = [
        CardInstance(instanceId: 'f1', cardId: 'ONE'),
        CardInstance(instanceId: 'f2', cardId: 'OTHER'),
      ];
      final state = match.state().copyWith(
        pendingPrompt: SelectFromRevealedPrompt(
          player: .p1,
          sourceInstanceId: 'p1_leader',
          revealedCards: found,
          eligibleInstanceIds: [for (final card in found) card.instanceId],
        ),
      );
      // One of them has seen these cards before.
      final warm = bot()..decide(match.state(hand: ['ONE', 'OTHER']), .p1);
      final PlannedMove(:scores) = warm.decide(state, .p1);
      expect(scores.toSet().length, greaterThan(2));
      expect(bot().decide(state, .p1).scores, scores);
    });
  });

  group('a free bot', () {
    // One that knows facts, so that it also has to get ready for the cards.
    BotNetwork free(int seed) => random(seed).knowing([
      for (final fact in commonFactsOf(catalog, cards: 5))
        BotNetwork.nameOfFact(fact),
    ]);
    final bot = PlanningBot(
      catalog,
      effort: const PlanningEffort(guesses: 1, moves: 100),
      weights: PlanningWeights(network: free(3), judge: free(4), isFree: true),
    );
    final engine = GameEngine(catalog);

    test('plays the same when the simple bot keeps it between moves', () {
      SoloBot solo() => SoloBot(
        catalog,
        difficulty: .planning,
        effort: const PlanningEffort(guesses: 2, moves: 4),
        weights: PlanningWeights(
          network: free(3),
          judge: free(4),
          isFree: true,
        ),
      );
      final kept = solo();
      // Other decks, so that it has to get ready for other cards.
      final others = <(GameState, PlayerSeat, List<GameAction>)>[];
      var state = engine
          .createMatch(
            matchId: 'o',
            p1Deck: buildEx02StarterDeck(),
            p2Deck: decks[0],
            seed: 4,
          )
          .valueOrNull!;
      final simple = SoloBot(catalog);
      while (!state.isGameOver && others.length < 60) {
        final seat =
            state.pendingPrompt?.player ??
            state.battle?.defenderSeat ??
            state.activePlayer;
        final legal = engine.legalActions(state, seat);
        if (legal.length > 1) {
          others.add((state, seat, legal));
        }
        state = engine
            .applyAction(state, seat, simple.chooseFrom(legal, state, seat))
            .valueOrNull!;
      }
      expect(
        others.where((other) => other.$1.pendingPrompt != null),
        isNotEmpty,
      );
      // From the end of one match to the start of another, and back.
      final mixed = [
        for (var i = 0; i < 12; i++) ...[
          choices[choices.length - 1 - i * 5],
          others[others.length - 1 - i * 5],
          choices[i * 5],
          others[i * 5],
        ],
      ];
      for (final (state, seat, _) in mixed) {
        final fresh = solo().decide(state, seat);
        final again = kept.decide(state, seat);
        expect(again.action.toJson(), fresh.action.toJson());
        expect(again.scores, fresh.scores);
      }
    });

    test('may do all that the game allows, but does not concede', () {
      for (final (state, seat, _) in choices.take(60)) {
        final legal = PlanningBot.freeMoves(
          engine.legalActions(state, seat),
          state,
          catalog,
        );
        final distinct = PlanningBot.distinctMoves(
          state,
          seat,
          legal,
          legal.first,
        );
        final PlannedMove(:moves, :why) = bot.decide(state, seat);
        expect(why, isNot(MoveReason.lethal));
        expect(moves, everyElement(isNot(isA<ConcedeAction>())));
        if (state.pendingPrompt is! ChooseTurnOrderPrompt) {
          expect(
            {for (final move in moves) jsonEncode(move.toJson())},
            {for (final move in distinct) jsonEncode(move.toJson())},
          );
        }
      }
    });

    test('can have a style, which wastes no Counters and attacks', () {
      final styles = [
        for (final style in [BotStyle.aggressive, BotStyle.careful])
          PlanningBot(
            catalog,
            effort: bot.effort,
            weights: bot.weights,
            style: style,
          ),
      ];
      final simple = SoloBot(catalog);
      var styled = 0;
      for (final (state, seat, _) in choices) {
        final PlannedMove(:action) = bot.decide(state, seat);
        for (final other in styles) {
          final planned = other.decide(state, seat);
          if (planned.why != .style) {
            expect(planned.action.toJson(), action.toJson());
            continue;
          }
          styled++;
          final legal = engine.legalActions(state, seat);
          final sensible = state.battle == null
              ? simple.withoutVoid(legal, state, seat)
              : simple.withoutWaste(legal, state, seat);
          expect([
            for (final move in sensible) jsonEncode(move.toJson()),
          ], contains(jsonEncode(planned.action.toJson())));
        }
      }
      expect(styled, greaterThan(20));
    });

    test('needs a network, and stays free when it is written and read', () {
      final json = bot.weights.toJson();
      final read = PlanningWeights.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, Object?>,
      );
      expect(read.isFree, isTrue);
      expect(const PlanningWeights().toJson(), isNot(contains('isFree')));
      expect(
        () => PlanningWeights.fromJson({...json}..remove('network')),
        throwsArgumentError,
      );
    });
  });

  test('changes nothing for a bot without one', () {
    expect(
      const PlanningWeights().toJson(),
      isNot(anyOf(contains('network'), contains('judge'))),
    );
  });
}
