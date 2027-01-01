import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final red = buildStarterDeck(.red);
  final green = buildStarterDeck(.green);

  MatchRecord log({
    PlayerSeat? winner = .p1,
    bool isOver = true,
    String mode = 'soloBot',
    MatchTerms terms = .standard,
    GameAction first = const ChooseTurnOrderAction(goFirst: true),
    PlayerSeat chooser = .p1,
  }) => MatchRecord(
    id: 'm',
    mode: mode,
    difficulty: 'tactical',
    p1Handle: 'Ann',
    p2Handle: 'Bot',
    startedAt: 5,
    cards: '',
    record: ReplayRecord(
      matchId: 'm',
      packVersion: '1',
      seed: 1,
      p1Deck: red,
      p2Deck: green,
      actions: [ReplayActionEntry(seq: 1, actor: chooser, action: first)],
      terms: terms,
    ),
    steps: const [],
    result: isOver ? MatchResult(winner: winner, reason: null, turns: 3) : null,
  );

  PlayedResult result({
    String deck = 'A',
    String leader = 'EX01-001',
    String opponent = 'EX01-002',
    bool? wentFirst = true,
    bool won = true,
  }) => PlayedResult(
    id: 'x',
    mode: 'ranked',
    startedAt: 1,
    deckName: deck,
    leaderId: leader,
    opponentLeaderId: opponent,
    wentFirst: wentFirst,
    won: won,
  );

  group('PlayedResult.of', () {
    test('keeps what counts of a match against the bot', () {
      final kept = PlayedResult.fromJson(PlayedResult.of(log())!.toJson());
      expect(kept.id, 'm');
      expect(kept.isAgainstBot, isTrue);
      expect(kept.difficulty, 'tactical');
      expect(kept.startedAt, 5);
      expect(kept.deckName, red.name);
      expect(kept.leaderId, red.leaderId);
      expect(kept.opponentLeaderId, green.leaderId);
      expect(kept.wentFirst, isTrue);
      expect(kept.won, isTrue);
      expect(PlayedResult.of(log(winner: .p2))!.won, isFalse);
    });

    test(
      'counts a game of a tournament against bots as one against the bot',
      () {
        final played = PlayedResult.of(
          log(mode: PlayedResult.botTournamentMode),
        )!;
        expect(played.mode, PlayedResult.soloMode);
        expect(played.isAgainstBot, isTrue);
      },
    );

    test('knows who went first, whoever chose', () {
      for (final (chooser, goFirst, wentFirst) in const [
        (PlayerSeat.p1, true, true),
        (PlayerSeat.p1, false, false),
        (PlayerSeat.p2, true, false),
        (PlayerSeat.p2, false, true),
      ]) {
        final played = PlayedResult.of(
          log(
            chooser: chooser,
            first: ChooseTurnOrderAction(goFirst: goFirst),
          ),
        )!;
        expect(played.wentFirst, wentFirst, reason: '$chooser $goFirst');
      }
      final gaveUp = PlayedResult.of(log(first: const ConcedeAction()))!;
      expect(gaveUp.wentFirst, isNull);
      expect(PlayedResult.fromJson(gaveUp.toJson()).wentFirst, isNull);
    });

    test('leaves out matches that say nothing about a deck', () {
      expect(PlayedResult.of(log(isOver: false)), isNull);
      expect(PlayedResult.of(log(winner: null)), isNull);
      for (final mode in ['goldfish', 'voyage', 'learning', 'try']) {
        expect(PlayedResult.of(log(mode: mode)), isNull, reason: mode);
      }
      const headStart = MatchTerms(p1: SeatTerms(extraCards: 1));
      expect(PlayedResult.of(log(terms: headStart)), isNull);
      expect(
        PlayedResult.of(log(terms: const MatchTerms(choosers: {.p1}))),
        isNotNull,
      );
    });
  });

  group('tallies', () {
    test('count wins by turn order, also if nobody chose', () {
      final tally = ResultTally([
        result(),
        result(won: false),
        result(wentFirst: false),
        result(wentFirst: null, won: false),
      ]);
      expect(tally.all, const WinCount(wins: 2, matches: 4));
      expect(tally.all.rate, 0.5);
      expect(tally.goingFirst, const WinCount(wins: 1, matches: 2));
      expect(tally.goingSecond, const WinCount(wins: 1, matches: 1));
      expect(ResultTally(const []).all.rate, isNull);
    });

    test(
      'put printings of a Leader together, but not decks of other names',
      () {
        final decks = talliesByDeck([
          result(deck: 'B'),
          result(),
          result(deck: 'A ', leader: 'EX01-001_P1', won: false),
          result(leader: 'EX01-009'),
        ]);
        expect(
          [
            for (final (deck, tally) in decks)
              (deck.leaderId, deck.name, tally.all),
          ],
          const [
            ('EX01-001', 'A', WinCount(wins: 1, matches: 2)),
            ('EX01-001', 'B', WinCount(wins: 1, matches: 1)),
            ('EX01-009', 'A', WinCount(wins: 1, matches: 1)),
          ],
        );
      },
    );

    test('list the most frequent opponent first', () {
      final opponents = talliesByOpponent([
        result(opponent: 'EX01-005'),
        result(opponent: 'EX01-004', won: false),
        result(opponent: 'EX01-004_P2'),
      ]);
      expect(
        [for (final (leader, tally) in opponents) (leader, tally.all)],
        const [
          ('EX01-004', WinCount(wins: 1, matches: 2)),
          ('EX01-005', WinCount(wins: 1, matches: 1)),
        ],
      );
    });
  });
}
