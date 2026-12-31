import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

Map<String, Object?> _move(Map<String, Object?> target, String to) => {
  'kind': 'moveCards',
  'target': target,
  'to': to,
  'minTargets': 1,
  'maxTargets': 1,
};

void main() {
  final match = SmallMatch([
    card('GEM', more: {'counter': 1000, 'cost': 1}),
    card(
      'SEEKER',
      effects: [
        {
          'kind': 'searchTopDeck',
          'lookCount': 3,
          'filter': at('deckTop', 'self', {
            'cardTypes': ['character'],
          }),
        },
      ],
    ),
    card(
      'DIGGER',
      effects: [
        {'kind': 'searchTopDeck', 'lookCount': 3, 'filter': at('deckTop')},
      ],
    ),
    card(
      'THROWER',
      effects: [
        {
          'kind': 'bounceToHand',
          'target': at('character', 'opponent'),
          'maxTargets': 1,
          'minTargets': 1,
        },
      ],
    ),
    card(
      'FINDER',
      effects: [
        {'kind': 'returnFromTrash', 'target': at('trash'), 'maxTargets': 1},
      ],
    ),
    card('HIDER', effects: [_move(at('hand'), 'deckBottom')]),
    card('BURIER', effects: [_move(at('hand'), 'lifeTop')]),
    card('TRASHER', effects: [_move(at('hand'), 'trash')]),
    card('TAKER', effects: [_move(at('life'), 'hand')]),
    card(
      'SPY',
      effects: [
        {'kind': 'revealHand', 'owner': 'opponent'},
      ],
    ),
    card('DRAWER', effects: drawOne),
  ]);
  List<String> mine(GameState state) => state.p1.shownInHand;
  List<String> theirs(GameState state) => state.p2.shownInHand;

  /// [state] with [ids] chosen, if its player is asked.
  GameState chosen(GameState state, List<String> ids) =>
      state.pendingPrompt == null ? state : match.choose(state, ids);

  /// The first player has two copies of GEM, and everybody knows of one.
  GameState withGem({List<String> hand = const [], List<String>? mine}) =>
      chosen(
        match.use(
          match.state(
            mine: ['FINDER', ...?mine],
            hand: ['GEM', ...hand],
            trash: ['GEM'],
          ),
          'finder',
        ),
        ['t_gem'],
      );

  group('everybody knows a card in a hand', () {
    test('that a search has shown', () {
      final asked = match.use(match.state(mine: ['SEEKER']), 'seeker');
      final after = match.act(
        asked,
        const SelectRevealedCardAction(chosenInstanceId: 'p1_d1'),
      );
      expect(mine(after), ['PLAIN']);
    });

    test('but not one that a search for any card has found', () {
      final asked = match.use(match.state(mine: ['DIGGER']), 'digger');
      final after = match.act(
        asked,
        const SelectRevealedCardAction(chosenInstanceId: 'p1_d1'),
      );
      expect(after.p1.hand, hasLength(1));
      expect(mine(after), isEmpty);
    });

    test('that was in play or in the trash', () {
      final bounced = chosen(
        match.use(match.state(mine: ['THROWER'], theirs: ['GEM']), 'thrower'),
        ['gem'],
      );
      expect(theirs(bounced), ['GEM']);
      expect(mine(withGem()), ['GEM']);
    });

    test('that was a Life card face up', () {
      GameState taken({required bool faceUp}) {
        final state = match.state(mine: ['TAKER'], life: ['GEM', 'PLAIN']);
        final board = state.p1;
        return match.use(
          state.withBoard(
            .p1,
            board.copyWith(
              life: [
                board.life.first.copyWith(faceUp: faceUp),
                board.life.last,
              ],
            ),
          ),
          'taker',
        );
      }

      expect(mine(taken(faceUp: true)), ['GEM']);
      final hidden = taken(faceUp: false);
      expect(hidden.p1.hand.single.cardId, 'GEM');
      expect(mine(hidden), isEmpty);
    });

    test('that its player has shown, only once', () {
      final state = match.state(
        mine: ['SPY', 'SPY'],
        theirHand: ['GEM', 'GEM', 'PLAIN'],
      );
      final once = match.use(state, 'spy');
      expect(theirs(once), unorderedEquals(['GEM', 'GEM', 'PLAIN']));
      expect(theirs(match.use(once, 'spy2')), theirs(once));
    });

    test('but not one that was drawn', () {
      final after = match.use(match.state(mine: ['DRAWER']), 'drawer');
      expect(after.p1.hand, hasLength(1));
      expect(mine(after), isEmpty);
    });
  });

  group('nobody knows it any more', () {
    test('once any copy of it was seen to leave', () {
      // The one that nobody has seen.
      final played = match.play(withGem(), 'gem');
      expect(played.p1.hand.single.instanceId, 't_gem');
      expect(mine(played), isEmpty);

      final trashed = chosen(match.use(withGem(mine: ['TRASHER']), 'trasher'), [
        'h_gem',
      ]);
      expect(mine(trashed), isEmpty);
    });

    test('but another card changes nothing', () {
      final played = match.play(withGem(hand: ['PLAIN']), 'plain');
      expect(mine(played), ['GEM']);
    });

    test('once a card has left that nobody saw', () {
      for (final (who, name) in [('HIDER', 'hider'), ('BURIER', 'burier')]) {
        for (final id in ['h_gem', 't_gem', 'h_plain']) {
          final hidden = chosen(
            match.use(withGem(hand: ['PLAIN'], mine: [who]), name),
            [id],
          );
          expect(hidden.p1.hand, hasLength(2));
          expect(mine(hidden), isEmpty, reason: '$who $id');
        }
      }
    });
  });

  group('the bot', () {
    final bot = PlanningBot(match.catalog);

    test('leaves a shown card in the hand of the opponent', () {
      final state = withGem(hand: ['PLAIN', 'PLAIN']);
      var both = 0;
      for (var seed = 0; seed < 40; seed++) {
        final guess = bot.guessFor(state, .p2, seed);
        final ids = [for (final card in guess.p1.hand) card.cardId];
        expect(ids, contains('GEM'));
        both += ids.where((id) => id == 'GEM').length - 1;
        // No card is lost or new.
        List<String> all(PlayerBoardState board) => [
          for (final card in [...board.hand, ...board.deck, ...board.life])
            card.cardId,
        ]..sort();
        expect(all(guess.p1), all(state.p1));
      }
      // It does not know of the other one.
      expect(both, inInclusiveRange(0, 20));
    });

    test('knows its own hand', () {
      final state = withGem(hand: ['PLAIN']);
      final guess = bot.guessFor(state, .p1, 1);
      expect(idsOf(guess.p1.hand), idsOf(state.p1.hand));
      expect(guess.p1.hand, state.p1.hand);
    });

    test('guesses the rest of an unknown deck around it', () {
      final state = withGem(hand: ['PLAIN', 'PLAIN']);
      final guess = withGuessedDeck(state, .p2, match.catalog);
      expect(guess.p1.shownInHand, ['GEM']);
      expect(guess.p1.hand.map((card) => card.cardId), contains('GEM'));
      final world = bot.guessFor(guess, .p2, 3);
      expect(world.p1.hand.map((card) => card.cardId), contains('GEM'));
    });
  });

  test('in whole matches, it is always a part of the hand', () {
    final catalog = buildDefaultCorsairCatalog();
    final engine = GameEngine(catalog);
    final bot = SoloBot(catalog);
    final decks = [
      for (final color in CardColor.values) buildStarterDeck(color),
    ];
    var shown = 0;
    for (var seed = 0; seed < decks.length * 2; seed++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: decks[seed % decks.length],
            p2Deck: decks[(seed + 1) % decks.length],
            seed: seed,
          )
          .valueOrNull!;
      while (!state.isGameOver) {
        final seat = state.waitsFor!;
        state = engine
            .applyAction(state, seat, bot.chooseAction(state, seat))
            .valueOrNull!;
        for (final board in [state.p1, state.p2]) {
          final hand = [for (final card in board.hand) card.cardId];
          for (final id in board.shownInHand) {
            shown++;
            expect(hand.remove(id), isTrue, reason: '$id in match $seed');
          }
        }
      }
    }
    expect(shown, greaterThan(0));
  });
}
