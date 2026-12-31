import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';

/// What `record_matches.dart` does, without files of its own, so that it also
/// runs as JavaScript (`record_matches_js.dart`): [read] gives the text of a
/// file, [write] takes what is written, and [say] what is said at the end.
/// `--out` only names the place in what is said.
void record(
  List<String> args, {
  required String Function(String path) read,
  required void Function(String text) write,
  required void Function(String text) say,
}) {
  String? option(String name) {
    final at = args.indexOf(name);
    return at < 0 || at + 1 >= args.length ? null : args[at + 1];
  }

  final out = option('--out') ?? '';
  final catalogFile = option('--catalog');
  final catalog = catalogFile == null
      ? buildDefaultCorsairCatalog()
      : CardCatalog.fromJson(_map(jsonDecode(read(catalogFile))));
  final decksFile = option('--decks');
  final decks = decksFile == null
      ? [
          for (final color in <CardColor>[.red, .blue, .green, .yellow])
            buildStarterDeck(color),
          buildEx02StarterDeck(),
        ]
      : [
          for (final deck in jsonDecode(read(decksFile)) as List<Object?>)
            DeckList.fromJson(_map(deck)),
        ];
  // Decks of any cards, so that every card of the catalog gets into a match.
  // Cards that every match is built around: one deck holds many of the
  // card, under a Leader that it asks for, against a deck that removes cards.
  final focus = [
    for (final id in (option('--focus') ?? '').split(','))
      if (id.isNotEmpty) catalog.require(id).id,
  ];
  // Cards that go into those decks as well.
  final together = [
    for (final id in (option('--with') ?? '').split(','))
      if (id.isNotEmpty) catalog.require(id).id,
  ];
  final everyCard = args.contains('--every-card') || focus.isNotEmpty;
  // A head start of some cards and Energy for each player, at random.
  final headStarts = args.contains('--head-starts');
  final leaders = [
    for (final card in catalog.byId.values)
      if (card.type == CardType.leader) card.id,
  ];
  final others = [
    for (final card in catalog.byId.values)
      if (card.type != CardType.leader) card.id,
  ];
  final written = {
    for (final card in catalog.byId.values)
      card.id: jsonEncode([for (final a in card.abilities) a.toJson()]),
  };
  // For each Leader, the cards whose abilities name it or one of its traits.
  final asksFor = {
    for (final id in everyCard ? leaders : const <String>[])
      id: [
        for (final other in others)
          if ([
            catalog.require(id).name,
            ...catalog.require(id).traits,
          ].any((word) => written[other]!.contains('"$word"')))
            other,
      ],
  };
  final sharesWith = {
    for (final id in everyCard ? leaders : const <String>[])
      id: [
        for (final other in others)
          if (catalog
              .require(other)
              .traits
              .any(catalog.require(id).traits.contains))
            other,
      ],
  };
  final removers = [
    for (final other in others)
      if (const [
        'koTarget',
        'koAll',
        'bounceToHand',
        'bottomDeck',
        'moveCards',
        'restTarget',
        'dealDamage',
      ].any((kind) => written[other]!.contains('"kind":"$kind"')))
        other,
  ];
  // Also what the bot's network reads at every step, and the moves that it
  // chooses from, of which one is taken.
  final network = args.contains('--bot')
      ? BotNetwork.untrained(catalog.byId.keys)
      : null;
  final input = network == null ? null : NetworkInput(network, catalog);
  // The bot that looks ahead chooses every move, and what it found out about
  // each decision is written down: `--plan <guesses> <moves>`.
  final planAt = args.indexOf('--plan');
  final effort = planAt < 0
      ? null
      : PlanningEffort(
          guesses: int.parse(args[planAt + 1]),
          moves: int.parse(args[planAt + 2]),
        );
  // With `--weights <file>`, it is the bot of that file, which has to be free
  // (`PlanningWeights.isFree`). Otherwise two networks that know nothing.
  final weights = switch (option('--weights')) {
    final path? => PlanningWeights.fromJson(
      jsonDecode(read(path)) as Map<String, Object?>,
    ),
    null when effort != null => PlanningWeights(
      isFree: true,
      network: BotNetwork.untrained(catalog.byId.keys, first: 16, second: 8),
      judge: BotNetwork.untrained(
        catalog.byId.keys,
        seed: 2,
        first: 16,
        second: 8,
      ),
    ),
    null => null,
  };
  final thinker = weights?.network;
  final planner = effort == null || weights == null
      ? null
      : PlanningBot(catalog, effort: effort, weights: weights);
  // How long the bot thought in all.
  final thinking = Stopwatch();
  // A network for the cards of a match, as the bot makes it for itself.
  Map<String, Object?> networkFor(BotNetwork network, GameState state) {
    final ready = network.forCards(catalog, {
      for (final board in [state.p1, state.p2]) ...[
        board.leader.cardId,
        for (final card in [...board.hand, ...board.life, ...board.deck])
          card.cardId,
      ],
    });
    return {
      'cards': ready.cards,
      'first': ready.layout.first,
      'second': ready.layout.second,
      'values': base64Encode(ready.values.buffer.asUint8List()),
    };
  }

  final writesLog = args.contains('--log');
  // Only plays, to measure how long the rules take.
  final timed = args.contains('--time');
  // Also tries moves that are not allowed, and writes down what happened.
  final triesWrong = args.contains('--wrong');
  final clock = Stopwatch()..start();
  final engine = GameEngine(catalog, writesLog: writesLog);
  void line(Map<String, Object?> json) => write('${jsonEncode(json)}\n');

  line({
    'catalog': {...catalog.toJson(), 'rules': catalog.rules.toJson()},
    'writesLog': writesLog,
    'plan': ?effort == null
        ? null
        : {
            // Without a file, the replay makes the same two networks.
            'cards': ?option('--weights') == null ? thinker!.cards : null,
            'guesses': effort.guesses,
            'moves': effort.moves,
          },
    'bot': ?network == null
        ? null
        : {
            'cards': network.cards,
            'first': network.layout.first,
            'second': network.layout.second,
          },
  });
  var rng = SeededRng(int.parse(option('--seed') ?? '1'));
  int below(int max) {
    final (value, next) = rng.nextInt(max);
    rng = next;
    return value;
  }

  final matches = int.parse(option('--matches') ?? '20');
  var steps = 0;
  var dealt = 0;
  var led = 0;
  final asked = <String, int>{};
  for (var match = 0; match < matches; match++) {
    // Each deck takes the next cards of the catalog, so that none is left out,
    // cards that ask for its Leader, and cards that share a trait with it.
    DeckList mixed() {
      final leader = leaders[led++ % leaders.length];
      final asking = asksFor[leader]!;
      final alike = sharesWith[leader]!;
      return DeckList(
        name: 'Every card',
        leaderId: leader,
        mainDeck: [
          for (var i = 0; i < 40; i++)
            DeckEntry(
              cardId: i < 15
                  ? others[dealt++ % others.length]
                  : i < 30 && asking.isNotEmpty
                  ? asking[(asked[leader] = (asked[leader] ?? 0) + 1) %
                        asking.length]
                  : alike.isNotEmpty && i < 36
                  ? alike[below(alike.length)]
                  : others[below(others.length)],
              count: 1,
            ),
        ],
      );
    }

    // Many of one card, under a Leader that it names where there is one.
    DeckList around(String card) {
      // The cards that it names come along.
      final named = [
        for (final other in catalog.byId.values)
          if (written[card]!.contains(jsonEncode(other.name))) other,
      ];
      final fitting = [
        for (final other in named)
          if (other.type == CardType.leader) other.id,
        for (final leader in leaders)
          if (asksFor[leader]!.contains(card)) leader,
      ];
      final partners = [
        ...together,
        for (final other in named)
          if (other.type != CardType.leader) other.id,
      ];
      // Without a Leader that it asks for, each one gets its turn.
      final leader = fitting.isEmpty
          ? leaders[led++ % leaders.length]
          : fitting[below(fitting.length)];
      final near = [...asksFor[leader]!, ...sharesWith[leader]!];
      return DeckList(
        name: 'Around $card',
        leaderId: leader,
        mainDeck: [
          for (var i = 0; i < 40; i++)
            DeckEntry(
              cardId: i < 14
                  ? card
                  : i < 26 && partners.isNotEmpty
                  ? partners[below(partners.length)]
                  : i < 32 && near.isNotEmpty
                  ? near[below(near.length)]
                  : others[below(others.length)],
              count: 1,
            ),
        ],
      );
    }

    DeckList removing() => DeckList(
      name: 'Removing',
      leaderId: leaders[below(leaders.length)],
      mainDeck: [
        for (var i = 0; i < 40; i++)
          DeckEntry(
            cardId: i < 24 && removers.isNotEmpty
                ? removers[below(removers.length)]
                : others[below(others.length)],
            count: 1,
          ),
      ],
    );

    final DeckList p1;
    final DeckList p2;
    if (focus.isNotEmpty) {
      final own = around(focus[match % focus.length]);
      final other = match ~/ focus.length % 3 == 2 ? mixed() : removing();
      (p1, p2) = match.isEven ? (own, other) : (other, own);
    } else {
      p1 = everyCard ? mixed() : decks[below(decks.length)];
      p2 = everyCard ? mixed() : decks[below(decks.length)];
    }
    SeatTerms headStart() => headStarts
        ? SeatTerms(
            extraCards: below(5),
            extraEnergy: below(6),
            moreEnergy: below(3),
          )
        : const SeatTerms();
    final terms = MatchTerms(
      freeDecks: everyCard,
      p1: headStart(),
      p2: headStart(),
    );
    final seed = below(0x7FFFFFFF);
    final created = engine.createMatch(
      matchId: 'm$match',
      p1Deck: p1,
      p2Deck: p2,
      seed: seed,
      terms: terms,
    );
    if (created.valueOrNull == null) {
      throw StateError(
        'Match $match cannot start with ${p1.leaderId} against '
        '${p2.leaderId}: ${created.errorOrNull?.message}',
      );
    }
    var state = created.valueOrNull!;
    if (!timed) {
      line({
        'match': match,
        'p1Deck': p1.toJson(),
        'p2Deck': p2.toJson(),
        'seed': seed,
        'terms': terms.toJson(),
        // `--networks` writes them also when they know nothing, for a check
        // that cannot make them itself.
        'networks':
            ?planner == null ||
                option('--weights') == null && !args.contains('--networks')
            ? null
            : {
                'moves': networkFor(weights!.network!, state),
                'judge': ?switch (weights.judge) {
                  final judge? => networkFor(judge, state),
                  null => null,
                },
              },
        'state': dumpState(state, writesLog: writesLog),
      });
    }
    final earlier = <GameAction>[];
    // No match takes this long unless something starts itself again forever.
    for (var step = 0; step < 4000 && !state.isGameOver; step++) {
      final seat = state.waitsFor!;
      final legal = engine.legalActions(state, seat);
      // What a network in training chooses from, and what it is shown.
      Map<String, Object?>? shown;
      var choices = legal;
      if (input != null) {
        final free = PlanningBot.freeMoves(legal, state, catalog);
        choices = PlanningBot.distinctMoves(state, seat, free, free.first);
        input
          ..readState(state, seat, seesAll: false)
          ..readMoves(state, seat, choices, null);
        shown = {
          'moves': [for (final move in choices) move.toJson()],
          'rows': input.rows.sublist(0, input.rowCount),
          'dense': [...input.dense],
          'moveStarts': [...input.moveStarts],
          'moveFeatures': [...input.moveFeatures],
          'moveAmounts': [...input.moveAmounts],
        };
        input.readState(state, seat, seesAll: true);
        shown['allRows'] = input.rows.sublist(0, input.rowCount);
        shown['allDense'] = [...input.dense];
      }
      thinking.start();
      final planned = planner?.decide(state, seat);
      thinking.stop();
      final action = planned?.action ?? choices[below(choices.length)];
      // Moves that should be refused: this one by the other player, and two
      // that were right at some earlier point.
      final wrong = <Map<String, Object?>>[];
      if (triesWrong) {
        final allowed = {
          for (final action in legal) jsonEncode(action.toJson()),
        };
        // One of them of a kind that is allowed now, where there is one, so
        // that what it names is what gets refused.
        final kinds = {for (final action in legal) action.runtimeType};
        final alike = [
          for (final move in earlier)
            if (kinds.contains(move.runtimeType)) move,
        ];
        final tries = [
          (seat.opponent, action),
          if (alike.isNotEmpty) (seat, alike[below(alike.length)]),
          for (var i = 0; i < 2 && earlier.isNotEmpty; i++)
            (seat, earlier[below(earlier.length)]),
        ];
        // And this move with one of its cards changed: to a card that an
        // earlier move named, or to a text that names no card.
        final twisted = _twisted(action.toJson(), [
          for (final move in earlier) ..._cardsOf(move.toJson()),
        ], below);
        if (twisted != null) tries.add((seat, GameAction.fromJson(twisted)));
        for (final (by, move) in tries) {
          if (by == seat && allowed.contains(jsonEncode(move.toJson()))) {
            continue;
          }
          final result = engine.applyAction(state, by, move);
          wrong.add({
            'seat': by.name,
            'action': move.toJson(),
            'code': ?result.errorOrNull?.code.name,
            'message': ?result.errorOrNull?.message,
            'state': ?switch (result.valueOrNull) {
              null => null,
              final next => dumpState(next, writesLog: writesLog),
            },
          });
        }
        if (earlier.length < 40) {
          earlier.add(action);
        } else {
          earlier[below(40)] = action;
        }
      }
      state = engine.applyAction(state, seat, action).valueOrNull!;
      if (!timed) {
        line({
          'seat': seat.name,
          'legal': [for (final action in legal) action.toJson()],
          'action': action.toJson(),
          'wrong': ?wrong.isEmpty ? null : wrong,
          'bot': ?shown,
          'plan': ?planned == null
              ? null
              : {
                  'moves': [for (final move in planned.moves) move.toJson()],
                  'scores': planned.scores,
                  'chances': planned.chances,
                  'why': planned.why.name,
                },
          'state': dumpState(state, writesLog: writesLog),
        });
      }
      steps++;
    }
  }
  // Decks with something wrong, for the deck check: one of the decks above
  // with a few changes, or any cards together.
  final deckChecks = int.parse(option('--deck-checks') ?? '0');
  final known = [for (final card in catalog.manifest.cards) card.id];
  final knownLeaders = [
    for (final card in catalog.manifest.cards)
      if (card.type == .leader) card.id,
  ];
  for (var check = 0; check < deckChecks; check++) {
    String any() => known[below(known.length)];
    // Some as another printing and in small letters.
    String written(String id) => switch (below(12)) {
      0 => '${id}_p1',
      1 => ' ${id.toLowerCase()} ',
      _ => id,
    };
    final from = decks[below(decks.length)];
    var leader = from.leaderId;
    var entries = [...from.mainDeck];
    if (below(5) == 0) {
      leader = knownLeaders[below(knownLeaders.length)];
      entries = [
        for (var i = 5 + below(14); i > 0; i--)
          DeckEntry(cardId: any(), count: 1 + below(4)),
      ];
    }
    for (var changes = below(4); changes > 0; changes--) {
      final at = entries.isEmpty ? 0 : below(entries.length);
      switch (below(10)) {
        case 0:
          leader = any();
        case 1:
          leader = written(knownLeaders[below(knownLeaders.length)]);
        case 2:
          leader = 'NO-LEADER';
        case 3 when entries.isNotEmpty:
          entries[at] = DeckEntry(
            cardId: entries[at].cardId,
            count: below(8) - 1,
          );
        case 4:
          entries.add(DeckEntry(cardId: written(any()), count: 1 + below(4)));
        case 5 when entries.isNotEmpty:
          entries.removeAt(at);
        case 6:
          entries.add(DeckEntry(cardId: 'NO-CARD-$check', count: 1 + below(2)));
        case 7 when entries.isNotEmpty:
          entries[at] = DeckEntry(cardId: any(), count: entries[at].count);
        case 8:
          entries = entries.sublist(0, below(entries.length + 1));
        case 9 when entries.isNotEmpty:
          entries.add(DeckEntry(cardId: written(entries[at].cardId), count: 1));
      }
    }
    // Read back as a deck that was sent is, which also cleans its IDs.
    final deck = DeckList.fromJson(
      DeckList(name: 'Check', leaderId: leader, mainDeck: entries).toJson(),
    );
    final against = decks[below(decks.length)];
    List<Object?> issues(List<DeckValidationIssue> found) => [
      for (final issue in found)
        {
          'code': issue.code.name,
          'message': issue.message,
          'cardId': issue.cardId,
        },
    ];
    String? refused(DeckList p1, DeckList p2, {required bool freeDecks}) =>
        switch (engine.createMatch(
          matchId: 'check',
          p1Deck: p1,
          p2Deck: p2,
          seed: 1,
          terms: MatchTerms(freeDecks: freeDecks),
        )) {
          EngineErr(:final error) => error.message,
          _ => null,
        };
    line({
      'deckCheck': deck.toJson(),
      'against': against.toJson(),
      'issues': issues(validateDeck(deck, catalog)),
      'free': issues(validateFreeDeck(deck, catalog)),
      'refused': [
        refused(deck, against, freeDecks: false),
        refused(against, deck, freeDecks: true),
      ],
    });
  }
  say('$matches matches, $steps steps: $out');
  if (planner != null) {
    say(
      'the bot thought for ${(thinking.elapsedMilliseconds / 1000).toStringAsFixed(2)} s, '
      '${(steps * 1000 / thinking.elapsedMilliseconds).toStringAsFixed(1)} decisions a second',
    );
  }
  if (timed) {
    final seconds = clock.elapsedMicroseconds / 1e6;
    say(
      '${seconds.toStringAsFixed(2)} s, '
      '${(steps / seconds).round()} steps a second',
    );
  }
}

Map<String, Object?> _map(Object? json) =>
    (json! as Map).cast<String, Object?>();

List<Object?> _steps(List<EffectStep> steps) => [
  for (final step in steps) step.toJson(),
];

List<Object?> _triggers(List<PendingTrigger> triggers) => [
  for (final trigger in triggers) trigger.toJson(),
];

List<Object?> _cards(List<CardInstance> cards) => [
  for (final card in cards) card.toJson(),
];

/// Everything in [state] that the rules go by, also what `toJson` of its parts
/// leaves out for the players. Only the log is left out unless [writesLog], and
/// on which spot each Character lies, which is only for the eye.
Map<String, Object?> dumpState(GameState state, {required bool writesLog}) => {
  'matchId': state.matchId,
  'turnNumber': state.turnNumber,
  'firstPlayer': state.firstPlayer.name,
  'activePlayer': state.activePlayer.name,
  'phase': state.phase.name,
  'turnPoint': _point(state.turnPoint),
  'p1': _board(state.p1),
  'p2': _board(state.p2),
  'battle': switch (state.battle) {
    null => null,
    final battle => {
      ...battle.toJson(),
      'point': _point(battle.point),
      'metTargets': battle.metTargets.toList(),
      'beforeDamage': switch (battle.beforeDamage) {
        null => null,
        final before => dumpState(before, writesLog: writesLog),
      },
      'isOver': battle.isOver,
      'atEnd': _triggers(battle.atEnd),
    },
  },
  'powerModifiers': [for (final m in state.powerModifiers) m.toJson()],
  'costModifiers': [for (final m in state.costModifiers) m.toJson()],
  'keywordModifiers': [for (final m in state.keywordModifiers) m.toJson()],
  'restrictions': [for (final r in state.restrictions) r.toJson()],
  'pendingPrompt': switch (state.pendingPrompt) {
    null => null,
    final prompt => {
      ...prompt.toJson(),
      ...switch (prompt) {
        SelectTargetsPrompt(:final remainingEffects) => {
          'remainingEffects': _steps(remainingEffects),
        },
        ChooseOptionPrompt(:final options, :final remainingEffects) => {
          'options': [for (final option in options) _steps(option)],
          'remainingEffects': _steps(remainingEffects),
        },
        SelectFromRevealedPrompt(
          :final abilityId,
          :final search,
          :final remainingEffects,
        ) =>
          {
            'abilityId': abilityId,
            'search': search?.toJson(),
            'remainingEffects': _steps(remainingEffects),
          },
        ArrangeCardsPrompt(:final controller, :final remainingEffects) => {
          'controller': controller?.name,
          'remainingEffects': _steps(remainingEffects),
        },
        _ => const <String, Object?>{},
      },
    },
  },
  'pendingTriggers': _triggers(state.pendingTriggers),
  'pendingRemovals': [
    for (final removal in state.pendingRemovals)
      {
        'controller': removal.controller.name,
        'sourceInstanceId': removal.sourceInstanceId,
        'abilityId': removal.abilityId,
        'effect': removal.effect?.toJson(),
        'targetIds': removal.targetIds,
        'leaving': removal.leaving.toList(),
        'offered': removal.offered.toList(),
        'remainingEffects': _steps(removal.remainingEffects),
        'moved': removal.moved,
        'isDamage': removal.isDamage,
      },
  ],
  'atEndOfTurn': _triggers(state.atEndOfTurn),
  'atOpponentsMain': _triggers(state.atOpponentsMain),
  'turnEnding': state.turnEnding,
  'nextTurnOf': state.nextTurnOf?.name,
  'handsTrashed': [for (final seat in state.handsTrashed) seat.name],
  'remembered': [
    for (final memory in state.remembered) turnMemoryToJson(memory),
  ],
  'moved': state.moved,
  'abilitySteps': state.abilitySteps,
  'rngState': state.rngState,
  'sequence': state.sequence,
  'winner': state.winner?.name,
  'endReason': state.endReason?.name,
  if (writesLog) 'log': [for (final entry in state.log) entry.toJson()],
};

Map<String, Object?>? _point(PhasePoint? point) =>
    point == null ? null : {'id': point.id, 'stepsDone': point.stepsDone};

Map<String, Object?> _board(PlayerBoardState board) => {
  'leader': board.leader.toJson(),
  'characters': _cards(board.characters),
  'stage': board.stage?.toJson(),
  'activeEnergy': board.activeEnergy,
  'restedEnergy': board.restedEnergy,
  'energyDeck': board.energyDeck,
  'deck': _cards(board.deck),
  'hand': _cards(board.hand),
  'shownInHand': board.shownInHand,
  'life': _cards(board.life),
  'trash': _cards(board.trash),
};

/// Texts that name no card of a match, as a move from outside can hold them.
const _noCards = ['zzz', 'p1_007', 'p2_32768', 'p1_65540', 'p3_1', 'p1_', '?'];

/// The cards that the move [json] names.
List<String> _cardsOf(Map<String, Object?> json) => [
  for (final MapEntry(:key, :value) in json.entries)
    if (key != 'kind' && key != 'abilityId')
      ...switch (value) {
        final String id => [id],
        final List<Object?> ids => ids.cast<String>(),
        _ => const <String>[],
      },
];

/// The move [json] with one of the cards that it names changed, or null if
/// it names none. Half of the time the new card is one of [others].
Map<String, Object?>? _twisted(
  Map<String, Object?> json,
  List<String> others,
  int Function(int) below,
) {
  final places = [
    for (final MapEntry(:key, :value) in json.entries)
      if (key != 'kind' && key != 'abilityId')
        if (value is String || (value is List<Object?> && value.isNotEmpty))
          key,
  ];
  if (places.isEmpty) return null;
  final place = places[below(places.length)];
  final card = others.isNotEmpty && below(2) == 0
      ? others[below(others.length)]
      : _noCards[below(_noCards.length)];
  return {
    ...json,
    place: switch (json[place]) {
      final List<Object?> ids => [...ids]..[below(ids.length)] = card,
      _ => card,
    },
  };
}
