import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:test/test.dart';

final _rules = lanternPackJson()['rules']! as Map<String, Object?>;

Map<String, Object?> _deck(int moths, {String id = 'lights'}) => {
  'id': id,
  'name': 'Lights',
  'leaderId': 'keeper',
  'mainDeck': [
    {'cardId': 'MOTH', 'count': moths},
    for (final card in ['SPARK', 'GLOW', 'BLAZE']) {'cardId': card, 'count': 5},
  ],
};

Matcher _refuses(String text) => throwsA(
  isA<ArgumentError>().having((e) => '${e.message}', 'message', contains(text)),
);

void main() {
  test('a pack keeps its rules and starter decks on the wire', () {
    final pack = lanternPack();
    expect(pack.replacesBuiltIn, isTrue);
    expect(pack.rules!.name, 'Lantern Duel');
    final again = CardPackManifest.fromJson(
      jsonDecode(jsonEncode(pack.toJson())) as Map<String, Object?>,
    );
    expect(again.toJson(), pack.toJson());
    expect(again.starterDecks.last.deck.leaderId, 'WARDEN');
  });

  test('its catalog has only its cards, rules, and decks', () {
    final catalog = buildDefaultCorsairCatalog(customPack: lanternPack());
    expect(catalog.byId, hasLength(6));
    expect(catalog.rules.id, 'lanterns');
    expect(catalog.starterDecks.map((d) => d.id), ['lights', 'shades']);
    final lights = catalog.starterDecks.first.deck;
    expect(catalog.opponentDeck(against: lights)?.leaderId, 'WARDEN');
    expect(catalog.opponentDeck()?.leaderId, 'KEEPER');
  });

  test('a pack can also replace the cards and keep the built-in rules', () {
    CardPackManifest pack(Map<String, Object?> changes) =>
        CardPackManifest.fromJson({
          ...buildStarterPackManifest().toJson(),
          'packId': 'own',
          'replacesBuiltIn': true,
          ...changes,
        });
    final red = StarterDeck(id: 'first', deck: buildStarterDeck(.red)).toJson();
    final catalog = buildDefaultCorsairCatalog(
      customPack: pack({
        'starterDecks': [red],
      }),
    );
    expect(catalog.packs.single.packId, 'own');
    expect(catalog.rules, same(GameRules.builtIn));
    expect(catalog.starterDecks.single.id, 'first');
    // The only deck there is plays against itself.
    expect(
      catalog.opponentDeck(against: catalog.starterDecks.single.deck),
      same(catalog.starterDecks.single.deck),
    );
    expect(
      () => buildDefaultCorsairCatalog(customPack: pack({})),
      _refuses('needs at least one deck in "starterDecks"'),
    );
  });

  test('the built-in cards come with the built-in decks', () {
    final all = buildDefaultCorsairCatalog();
    expect(all.starterDecks.map((d) => d.id), [
      'red',
      'green',
      'blue',
      'purple',
      'black',
      'yellow',
      ex02StarterDeckId,
    ]);
    expect(buildStarterCatalog().starterDecks, hasLength(6));
    final [red, _, blue, ...] = all.starterDecks;
    expect(all.opponentDeck(against: red.deck), same(blue.deck));
    expect(all.opponentDeck(against: blue.deck), same(red.deck));
    // A pack that only adds cards can bring other decks to start with.
    final added = buildDefaultCorsairCatalog(
      customPack: CardPackManifest(
        packId: 'own',
        name: 'Own',
        version: '1',
        cards: const [],
        starterDecks: [StarterDeck(id: 'own', deck: red.deck)],
      ),
    );
    expect(added.starterDecks.single.id, 'own');
    expect(added.byId, hasLength(all.byId.length));
    // Opened alone, such a pack has none.
    final alone = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'own',
        name: 'Own',
        version: '1',
        cards: const [],
      ),
    );
    expect(alone.starterDecks, isEmpty);
    expect(alone.opponentDeck(), isNull);
  });

  test('the bot takes other cards if every deck has the same Leader', () {
    final json = lanternPackJson();
    final [first, second] = json['starterDecks']! as List<Object?>;
    final catalog = CardCatalog.fromManifest(
      CardPackManifest.fromJson({
        ...json,
        'cards': [
          ...json['cards']! as List<Object?>,
          const {
            'id': 'EMBER',
            'name': 'Ember',
            'type': 'character',
            'colors': ['red'],
            'cost': 3,
            'power': 7,
          },
        ],
        'starterDecks': [
          first,
          {
            ...second! as Map<String, Object?>,
            'leaderId': (first! as Map)['leaderId'],
            'mainDeck': [
              ...(second as Map)['mainDeck']! as List<Object?>,
              const {'cardId': 'EMBER', 'count': 1},
            ],
          },
        ],
      }),
    );
    final [one, other] = [for (final d in catalog.starterDecks) d.deck];
    expect(catalog.opponentDeck(against: one), same(other));
    expect(catalog.opponentDeck(against: other), same(one));
  });

  test('decks of a pack that adds cards wait for the others', () {
    final red = buildStarterDeck(.red);
    CardPackManifest pack({bool replaces = false}) => CardPackManifest(
      packId: 'more',
      name: 'More',
      version: '1',
      replacesBuiltIn: replaces,
      cards: [
        for (var i = 1; i <= 13; i++)
          CardDefinition(
            id: 'OWN-$i',
            name: 'Own $i',
            type: .character,
            colors: const {.red},
            cost: 1,
            power: 1000,
          ),
        CardDefinition(
          id: 'OWN-L',
          name: 'Own Leader',
          type: .leader,
          colors: const {.red},
          power: 5000,
          life: 4,
        ),
      ],
      starterDecks: [StarterDeck(id: 'mine', deck: red)],
    );
    final alone = CardCatalog.fromManifest(pack());
    expect(alone.starterDecks, isEmpty);
    expect(
      buildDefaultCorsairCatalog(customPack: pack()).starterDecks.single.id,
      'mine',
    );
    expect(
      () => CardCatalog.fromManifest(pack(replaces: true)),
      throwsArgumentError,
    );

    // The Tactical bot looks ahead with a stand-in for hidden cards.
    final own = DeckList(
      name: 'Own',
      leaderId: 'OWN-L',
      mainDeck: [
        for (var i = 1; i <= 13; i++)
          DeckEntry(cardId: 'OWN-$i', count: i > 11 ? 3 : 4),
      ],
    );
    final engine = GameEngine(alone);
    final bot = SoloBot(alone, difficulty: .tactical);
    var state = engine
        .createMatch(matchId: 'm', p1Deck: own, p2Deck: own, seed: 1)
        .valueOrNull!;
    for (var i = 0; i < 40 && !state.isGameOver; i++) {
      for (final seat in PlayerSeat.values) {
        if (engine.legalActions(state, seat).isNotEmpty) {
          state = engine
              .applyAction(state, seat, bot.chooseAction(state, seat))
              .valueOrNull!;
          break;
        }
      }
    }
    expect(state.turnNumber, greaterThan(2));
  });

  test('starter decks have to fit the rules of the pack', () {
    void load(Map<String, Object?> changes) =>
        buildDefaultCorsairCatalog(customPack: lanternPack(changes));
    expect(
      () => load({'starterDecks': null}),
      _refuses('needs at least one deck'),
    );
    expect(
      () => load({
        'starterDecks': [_deck(4)],
      }),
      _refuses(
        'Starter deck "lights" is not allowed: Main deck has 19 cards '
        '(must be 20 to 24).',
      ),
    );
    expect(
      () => load({
        'starterDecks': [_deck(5), _deck(5)],
      }),
      _refuses('two starter decks with the id "lights"'),
    );
    expect(
      () => load({
        'starterDecks': [
          {..._deck(5), 'leaderId': 'EX01-001'},
        ],
      }),
      _refuses('Leader "EX01-001" does not exist'),
    );
  });

  test('parse says what is wrong with rules and decks', () {
    void refuses(Map<String, Object?> changes, String text) => expect(
      () => lanternPack(changes),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains(text),
        ),
      ),
    );
    refuses({
      'rules': {..._rules, 'luck': 7},
    }, '"luck" of the rules is not something that this version knows.');
    refuses({'rules': 'chess'}, 'the rules must be an object');
    refuses({'replacesBuiltIn': 'yes'}, 'must be true or false');
    refuses({
      'starterDecks': [
        {..._deck(5), 'color': 'red'},
      ],
    }, '"color" of a starter deck');
    refuses({
      'starterDecks': [_deck(0)],
    }, 'must be at least 1');
  });

  test('parse names every card that has something unknown or wrong', () {
    Map<String, Object?> card(String id, Map<String, Object?> more) => {
      'id': id,
      'name': id,
      'type': 'character',
      'colors': ['red'],
      'cost': 1,
      'power': 1000,
      ...more,
    };
    Map<String, Object?> ability(Map<String, Object?> target) => {
      'abilities': [
        {
          'id': 'a',
          'trigger': 'onPlay',
          'effects': [
            {
              'kind': 'koTarget',
              'target': {'owner': 'opponent', 'zone': 'character', ...target},
            },
          ],
        },
      ],
    };
    String messageOf(List<Object?> cards, [Map<String, Object?>? more]) {
      try {
        CardPackManifest.parse(
          jsonEncode({
            'packId': 'x',
            'name': 'X',
            'version': '1',
            'cards': cards,
            ...?more,
          }),
        );
      } on FormatException catch (error) {
        return error.message;
      }
      return '';
    }

    final good = card('GOOD', ability(const {'maxCost': 3}));
    expect(messageOf([good]), isEmpty);
    final message = messageOf([
      card('TYPO', ability(const {'attribute': 'slash'})),
      good,
      card('CHEAP', const {'cost': '1'}),
      card('ODD', ability(const {'zone': 'moon'})),
      'nonsense',
      card(
        'EITHER',
        ability(const {
          'anyOf': [
            {'maxCost': 3},
            {'maxCots': 3},
          ],
        }),
      ),
    ]);
    expect(message, contains('5 cards have a mistake.'));
    expect(
      message,
      contains('"abilities.effects.target.anyOf.maxCots" of card "EITHER"'),
    );
    expect(
      message,
      contains(
        '"abilities.effects.target.attribute" of card "TYPO" is not something '
        'that this version knows.',
      ),
    );
    expect(message, contains('card "CHEAP" has a wrong type'));
    expect(message, contains('(in card "ODD", "zone")'));
    expect(message, contains('card number 5 must be an object.'));
    expect(message, isNot(contains('GOOD')));

    final many = messageOf([
      for (var i = 0; i < 25; i++) card('C$i', const {'luck': 7}),
    ]);
    expect(many, contains('25 cards have a mistake.'));
    expect(many.split('\n'), hasLength(22));
    expect(many, endsWith('And 5 more.'));

    expect(
      messageOf(
        [good],
        const {
          'learning': [
            {
              'id': 'first',
              'deck': {
                'name': 'D',
                'leaderId': 'GOOD',
                'mainDeck': [
                  {'cardId': 'GOOD', 'count': 2, 'cuont': 4},
                ],
              },
            },
          ],
        },
      ),
      contains('cuont'),
    );
    expect(
      messageOf([good], const {'motto': 'Ahoy'}),
      contains('"motto" of the pack is not something that this version knows.'),
    );
  });

  test('parse also refuses decks that do not fit beside a voyage', () {
    String pack(int moths, List<String> pool) => jsonEncode(
      lanternPackJson({
        'starterDecks': [_deck(moths)],
        'voyage': {'pool': pool},
      }),
    );
    final good = CardPackManifest.parse(pack(5, ['MOTH']));
    expect(good.voyage!.pool, ['MOTH']);
    for (final (text, message) in [
      (pack(1, ['MOTH']), 'Starter deck "lights" is not allowed'),
      (pack(5, ['MISSING']), 'voyage.pool: there is no card MISSING'),
    ]) {
      expect(
        () => CardPackManifest.parse(text),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    }
  });

  test('the fingerprint changes with the rules, but not for the built-in', () {
    String of(Map<String, Object?> changes) =>
        buildDefaultCorsairCatalog(customPack: lanternPack(changes))
            .fingerprint;
    expect(of({}), of({'name': 'Other'}));
    expect(
      of({}),
      isNot(
        of({
          'rules': {..._rules, 'name': 'Other'},
        }),
      ),
    );
    // Clients from before there were rules in packs count only the cards.
    var (a, b) = (1, 1);
    final builtIn = buildDefaultCorsairCatalog();
    for (final id in builtIn.byId.keys.toList()..sort()) {
      for (final unit in jsonEncode(builtIn.byId[id]!.toJson()).codeUnits) {
        a = (a * 31 + unit) % 0x7FFFFFFF;
        b = (b * 257 + unit) % 0x7FFFFFFF;
      }
    }
    expect(
      builtIn.fingerprint,
      '${a.toRadixString(16)}-${b.toRadixString(16)}',
    );
  });

  test('a player sees which phase of the turn it is', () {
    final catalog = buildDefaultCorsairCatalog(customPack: lanternPack());
    final GameRules(:turn) = catalog.rules;
    final engine = GameEngine(catalog);
    final [lights, shades] = catalog.starterDecks;
    var state = (engine.createMatch(
      p1Deck: lights.deck,
      p2Deck: shades.deck,
      seed: 3,
      matchId: 'm',
    ) as EngineOk<GameState>).value;
    final seen = <String>[];
    while (state.turnNumber < 3) {
      final view = projectGameState(state, .p1);
      final again = ProjectedGameState.fromJson(
        jsonDecode(jsonEncode(view.toJson())) as Map<String, Object?>,
      );
      expect(again.toJson(), view.toJson());
      if (state.pendingPrompt == null) {
        seen.add(again.turnPhase(catalog.rules)!.name);
      }
      final next = engine.applyAction(
        state,
        state.activePlayer,
        // The only prompt is that for too many cards in hand.
        state.pendingPrompt == null
            ? const EndMainPhaseAction()
            : SoloBot(catalog).chooseAction(state, state.activePlayer),
      );
      state = (next as EngineOk<GameState>).value;
    }
    expect(seen, containsAllInOrder(['Plans', 'Plans', 'Clash', 'regroup']));

    // A server from before this field, or a stored replay, does not say it.
    final old = projectGameState(state, .p1).toJson()..remove('turnPhase');
    expect(
      ProjectedGameState.fromJson(old).turnPhase(catalog.rules)!.id,
      'plans',
    );

    expect(turn.isLastToAct(turn.phases['plans']!), isFalse);
    expect(turn.isLastToAct(turn.phases['clash']!), isFalse);
    expect(turn.isLastToAct(turn.phases['regroup']!), isTrue);
  });

  test('rules say what the screens show', () {
    final lanterns = lanternPack().rules!;
    expect(lanterns.deckSizeLabel, '20–24');
    expect(lanterns.uses(.attach), isFalse);
    expect(lanterns.uses(.counter), isFalse);
    final GameRules(:deckSizeLabel, :uses) = GameRules.builtIn;
    expect(deckSizeLabel, '50');
    expect(RulesAction.values.every(uses), isTrue);
  });

  test('a game has its own words, and the built-in ones for the rest', () {
    CardCatalog catalog([Map<String, Object?> changes = const {}]) =>
        buildDefaultCorsairCatalog(customPack: lanternPack(changes));
    final words = catalog().words;
    expect(words.countOf(1, .character), '1 Ally');
    expect(words.countOf(2, .character), '2 Allies');
    expect(words.cardType(.leader), 'Leader');
    expect(words.life, 'Wick');
    expect(words.knockedOut, 'KO');
    expect(words.keyword(.rush), 'Swift');
    expect(words.keyword(.banish), 'Banish');
    expect(GameRules.builtIn.words.toJson(), isEmpty);

    // The older field of a pack for the word for Energy is the stronger one.
    expect(catalog().manifest.resourceLabel, 'Oil');
    expect(lanternPack().toJson(), isNot(contains('resourceLabel')));
    final wax = lanternPack({'resourceLabel': 'Wax'});
    expect(CardPackManifest.fromJson(wax.toJson()).resourceLabel, 'Wax');
    expect(catalog({'resourceLabel': 'Wax'}).words.energy, 'Wax');
    expect(catalog({'resourceLabel': 'Wax'}).words.life, 'Wick');
  });

  test('a plural is the singular with an "s", unless it is given', () {
    GameWords words(Map<String, Object?> json) =>
        GameRules.fromJson({..._rules, 'words': json}).words;
    expect(words({'event': 'Trick'}).events, 'Tricks');
    final odd = words({'leader': 'Captain', 'leaders': 'Leaders'});
    expect(words(odd.toJson()).leaders, 'Leaders');
    final ability = words({'trigger': 'Ability', 'triggers': 'Abilities'});
    expect(words(ability.toJson()).triggers, 'Abilities');
    expect(ability.withEnergy('Oil').triggers, 'Abilities');
  });

  test('words that are not known are refused', () {
    void refuses(Map<String, Object?> changes, String text) => expect(
      () => GameRules.fromJson({..._rules, ...changes}),
      _refuses(text),
    );
    refuses({
      'words': {'lief': 'Wick'},
    }, '"lief" of "words" of the rules is not something');
    refuses({
      'words': {'life': ' '},
    }, '"life" of "words" of the rules is missing');
    refuses({
      'keywordNames': {'fast': 'Swift'},
    }, '"fast" of "keywordNames" of the rules is not something');
  });
}
