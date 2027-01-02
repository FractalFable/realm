import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

import 'small_match.dart';

void main() {
  const digs = [
    {'kind': 'playFromTrash', 'maxCost': 4},
  ];
  final cards = [
    card('SMALL', more: {'cost': 1, 'power': 1000}),
    card('BIG', more: {'cost': 6, 'power': 8000}),
    // Worth less in play than it is in the hand.
    card('SHIELD', more: {'cost': 3, 'power': 4000, 'counter': 2000}),
    card('FOUR', more: {'cost': 4, 'power': 5000}),
    card(
      'HARBOR',
      effects: digs,
      ability: {
        'costs': [
          {'kind': 'restSelf'},
        ],
      },
      more: {'type': 'stage', 'power': null},
    ),
    card(
      'SPELL',
      effects: [...digs, ...drawOne],
      ability: {'trigger': 'onPlay'},
      more: {'type': 'event', 'cost': 0, 'power': null},
    ),
  ];
  final match = SmallMatch(cards);
  final strict = SmallMatch(
    cards,
    rules: (jsonDecode(builtInRulesJson) as Map<String, Object?>)
      ..['board'] = {'characters': 5, 'whenFull': 'refuse'},
  );

  /// [mine] with the Stage that plays from the trash.
  GameState harbor(
    SmallMatch match,
    List<String> mine, {
    List<String> trash = const ['PLAIN'],
  }) {
    final state = match.state(mine: mine, trash: trash);
    return state.withBoard(
      .p1,
      state.p1.copyWith(
        stage: CardInstance(
          instanceId: 'harbor',
          cardId: 'HARBOR',
          turnPlayed: 1,
        ),
      ),
    );
  }

  const full = ['BIG', 'BIG', 'BIG', 'BIG', 'SMALL'];

  group('a Character from the trash on a full board', () {
    test('comes once the player has chosen who makes room', () {
      final state = harbor(
        match,
        full,
        trash: ['PLAIN', 'BIG'],
      ).copyWith(choosers: const {.p1});
      var next = match.use(state, 'harbor');
      expect(
        (next.pendingPrompt! as SelectTargetsPrompt).candidateInstanceIds,
        ['t_plain'],
      );
      next = match.choose(next, ['t_plain']);
      final room = next.pendingPrompt! as SelectTargetsPrompt;
      expect(room.candidateInstanceIds, idsOf(state.p1.characters));
      expect((room.minTargets, room.maxTargets), (1, 1));
      next = match.choose(next, ['big2']);
      expect(next.pendingPrompt, isNull);
      expect(idsOf(next.p1.characters), [
        'big',
        'big3',
        'big4',
        'small',
        't_plain',
      ]);
      expect(idsOf(next.p1.trash), ['t_big', 'big2']);
    });

    test('is still up to the player', () {
      final state = harbor(match, full).copyWith(choosers: const {.p1});
      final next = match.choose(match.use(state, 'harbor'), []);
      expect(next.pendingPrompt, isNull);
      expect(idsOf(next.p1.characters), idsOf(state.p1.characters));
    });

    test('does not stop the rest of the effect', () {
      final state = match.state(mine: full, hand: ['SPELL'], trash: ['PLAIN']);
      final next = match.choose(match.play(state, 'spell'), ['small']);
      expect(idsOf(next.p1.characters).last, 't_plain');
      expect(idsOf(next.p1.hand), ['p1_d0']);
    });

    test('does not come where the rules take no more', () {
      final next = strict.use(harbor(strict, full), 'harbor');
      expect(next.pendingPrompt, isNull);
      expect(next.p1.characters, hasLength(5));
    });

    test('does not come in a match from before that question', () {
      final old = harbor(match, full).copyWith(skipsWhenFull: true);
      final next = match.use(old, 'harbor');
      expect(next.pendingPrompt, isNull);
      expect(idsOf(next.p1.trash), ['t_plain']);
      // There it came only if there was a place.
      final free = harbor(match, ['BIG']).copyWith(skipsWhenFull: true);
      expect(match.use(free, 'harbor').p1.characters, hasLength(2));
    });
  });

  test('matches from before keep what they did', () {
    expect(MatchTerms.fromJson(const {}).skipsWhenFull, isTrue);
    for (final terms in const [
      MatchTerms.standard,
      MatchTerms(skipsWhenFull: true),
    ]) {
      expect(MatchTerms.fromJson(terms.toJson()), terms);
    }
    expect(MatchTerms.standard, isNot(const MatchTerms(skipsWhenFull: true)));
  });

  for (final difficulty in BotDifficulty.values) {
    // The novice picks at random.
    if (difficulty == .novice) continue;
    group('the ${difficulty.name} bot', () {
      final bot = SoloBot(match.catalog, difficulty: difficulty);
      GameState answered(GameState state) {
        var next = state;
        while (next.pendingPrompt != null) {
          next = match.act(next, bot.chooseAction(next, .p1));
        }
        return next;
      }

      /// Whether it uses the Stage before its turn ends.
      bool uses(GameState state) {
        // Nobody attacks, so that the match goes on.
        var next = idsOf(state.p1.characters).fold(state, match.rested);
        for (var i = 0; i < 20 && next.activePlayer == .p1; i++) {
          final seat =
              next.pendingPrompt?.player ??
              next.battle?.defenderSeat ??
              PlayerSeat.p1;
          final action = bot.chooseAction(next, seat);
          if (action is ActivateAbilityAction) return true;
          next = match.act(next, action);
        }
        return false;
      }

      test('gives up its weakest Character for a better one', () {
        final state = harbor(match, full);
        expect(uses(state), isTrue);
        final next = answered(match.use(state, 'harbor'));
        expect(idsOf(next.p1.characters), [
          'big',
          'big2',
          'big3',
          'big4',
          't_plain',
        ]);
      });

      test('counts only what a Character is worth in play', () {
        // Its Counter does not save the weakest one.
        final state = harbor(match, ['BIG', 'BIG', 'BIG', 'FOUR', 'SHIELD']);
        final next = answered(match.use(state, 'harbor'));
        expect(idsOf(next.p1.trash), ['shield']);
        // Nor does it hide the card that is worth the room.
        final other = harbor(
          match,
          ['BIG', 'BIG', 'BIG', 'BIG', 'PLAIN'],
          trash: ['SHIELD', 'FOUR'],
        );
        // Everybody has attacked already.
        final late = idsOf(other.p1.characters).fold(other, match.rested);
        final done = answered(match.use(late, 'harbor'));
        expect(idsOf(done.p1.characters).last, 't_four');
        expect(idsOf(done.p1.trash), ['t_shield', 'plain']);
      });

      test('but not for a worse one', () {
        final state = harbor(match, ['BIG', 'BIG', 'BIG', 'BIG', 'BIG']);
        expect(uses(state), isFalse);
        final next = answered(
          match.use(
            harbor(
              match,
              ['BIG', 'BIG', 'BIG', 'BIG', 'BIG'],
              trash: ['PLAIN', 'SMALL'],
            ),
            'harbor',
          ),
        );
        expect(
          idsOf(next.p1.characters).every((id) => id.startsWith('b')),
          isTrue,
        );
      });
    });
  }
}
