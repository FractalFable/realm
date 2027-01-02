import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('CardPackResponse round trips with and without a pack', () {
    final pack = buildEx02PackManifest();
    final json = getCardPack.encodeResponse(
      CardPackResponse(
        pack: pack,
        catalogFingerprint: 'a-b',
        botVersion: 'c-d',
      ),
    );
    expect(getCardPack.decodeResponse(json).pack?.toJson(), pack.toJson());
    expect(getCardPack.decodeResponse(json).catalogFingerprint, 'a-b');
    expect(getCardPack.decodeResponse(json).botVersion, 'c-d');
    expect(
      () => getCardVersion.decodeResponse(const {
        'catalogFingerprint': 'a-b',
        'botVersion': 1,
      }),
      throwsArgumentError,
    );
    const none = CardPackResponse(pack: null);
    expect(
      getCardPack.decodeResponse(getCardPack.encodeResponse(none)).pack,
      isNull,
    );
    expect(
      () => getCardPack.decodeResponse(const {'pack': 'x'}),
      throwsArgumentError,
    );
    expect(
      getCardPack.decodeResponse(const {'pack': null}).catalogFingerprint,
      isNull,
    );
  });

  test('CorsairConfigDto round-trips JSON cleanly', () {
    const dto = CorsairConfigDto(registrationMode: .open, packVersion: '1.0.0');
    expect(CorsairConfigDto.fromJson(dto.toJson()), equals(dto));
  });

  test('RegisterPlayerRequest does not print password in toString', () {
    const req = RegisterPlayerRequest(
      email: 'player@example.com',
      password: 'very-secret-passphrase',
      handle: 'CaptainOne',
    );
    expect(req.toString(), isNot(contains('very-secret-passphrase')));
  });

  test('MatchClientMessage and MatchServerMessage round-trip JSON', () {
    final catalog = buildStarterCatalog();
    final engine = GameEngine(catalog);
    final match = engine
        .createMatch(
          matchId: 'm-1',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.green),
          seed: 7,
        )
        .valueOrNull!;
    final projected = projectGameState(match, .p1);

    final snapshot = MatchSnapshotMessage(
      state: projected,
      p1Handle: 'Alice',
      p2Handle: 'Bob',
    );
    final decoded =
        MatchServerMessage.fromJson(snapshot.toJson()) as MatchSnapshotMessage;
    expect(decoded.p1Handle, equals('Alice'));
    expect(decoded.state.matchId, equals('m-1'));
    expect(decoded.state.viewer, equals(ViewerRole.p1));
    expect(decoded.turnClock, isNull);

    final timed = MatchServerMessage.fromJson(
      MatchSnapshotMessage(
        state: projected,
        p1Handle: 'Alice',
        p2Handle: 'Bob',
        turnClock: const TurnClockDto(seat: .p2, remainingMs: 1500),
      ).toJson(),
    ) as MatchSnapshotMessage;
    expect(timed.turnClock?.seat, PlayerSeat.p2);
    expect(timed.turnClock?.remainingMs, 1500);

    const clientMsg = SubmitMatchActionMessage(
      expectedSequence: 0,
      action: ChooseTurnOrderAction(goFirst: true),
    );
    final decodedClient = MatchClientMessage.fromJson(
      clientMsg.toJson(),
    ) as SubmitMatchActionMessage;
    expect(decodedClient.expectedSequence, equals(0));
    expect(decodedClient.action, isA<ChooseTurnOrderAction>());
  });

  test('looks survive the wire, but no text that somebody could read', () {
    const look = MatchLook(
      mat: MatchDesign(pattern: 'waves', color: 'ocean'),
      sleeve: MatchDesign(pattern: 'aNewOne', color: 'rose'),
      sleevePicture: MatchPicture(id: 'k1', x: 0.25, y: 1, zoom: 4),
      arrow: 'fire',
      arrowColor: 'blue',
    );
    final sent = MatchClientMessage.fromJson(
      const SetMatchLookMessage(look: look).toJson(),
    );
    expect((sent as SetMatchLookMessage).look, look);
    for (final looks in [
      <PlayerSeat, MatchLook>{},
      {PlayerSeat.p1: look, PlayerSeat.p2: const MatchLook()},
    ]) {
      final got = MatchServerMessage.fromJson(
        MatchLooksMessage(looks: looks).toJson(),
      );
      expect((got as MatchLooksMessage).looks, looks);
    }
    for (final bad in [
      {'arrow': 'you lose'},
      {'arrowColor': ''},
      {'arrow': 'a' * 25},
      {
        'mat': {'pattern': 'https://example.com', 'color': 'rose'},
      },
      {
        'sleeve': {'pattern': 'waves\n', 'color': 'rose'},
      },
      for (final (x, y, zoom) in const [
        (-0.1, 0.5, 1),
        (0.5, 1.1, 1),
        (0.5, 0.5, 0.9),
        (0.5, 0.5, 5),
        (double.nan, 0.5, 1),
      ])
        {
          'matPicture': {'id': 'a', 'x': x, 'y': y, 'zoom': zoom},
        },
      {
        'matPicture': {'id': '../a', 'x': 0.5, 'y': 0.5, 'zoom': 1},
      },
    ]) {
      expect(() => MatchLook.fromJson(bad), throwsArgumentError);
    }
  });

  test('SetCheckpointRequest round-trips JSON and rejects bad input', () {
    const request = SetCheckpointRequest(matchId: 'm-1', sequence: 7);
    final decoded = setCheckpoint.decodeRequest(
      setCheckpoint.encodeRequest(request),
    );
    expect(decoded.matchId, 'm-1');
    expect(decoded.sequence, 7);
    expect(
      () => setCheckpoint.decodeRequest(const {'matchId': 'm-1'}),
      throwsA(isA<TypeError>()),
    );
  });

  test('GiveUpMatchRequest round-trips JSON and rejects bad input', () {
    final decoded = giveUpMatch.decodeRequest(
      giveUpMatch.encodeRequest(const GiveUpMatchRequest(matchId: 'm-1')),
    );
    expect(decoded.matchId, 'm-1');
    expect(
      () => giveUpMatch.decodeRequest(const {}),
      throwsA(isA<TypeError>()),
    );
  });

  test('Deck, room, matchmaking, and replay DTOs round-trip JSON', () {
    final now = DateTime.utc(2026, 12, 24, 12);
    final deck = SavedDeckDto(
      id: 'd-1',
      name: 'Crimson Starter',
      leaderId: buildStarterDeck(.red).leaderId,
      mainDeck: buildStarterDeck(.red).mainDeck,
      isValid: true,
      updatedAt: now,
    );
    final decodedDeck = SavedDeckDto.fromJson(deck.toJson());
    expect(decodedDeck.id, equals('d-1'));
    expect(decodedDeck.toDeckList().mainDeckCount, equals(50));

    final room = RoomSummaryDto(
      id: 'r-1',
      code: 'AB12CD',
      title: 'Friendly Match',
      visibility: .publicRoom,
      status: .waiting,
      hostHandle: 'Alice',
      allowSpectators: true,
      createdAt: now,
    );
    expect(RoomSummaryDto.fromJson(room.toJson()).code, equals('AB12CD'));

    final status = MatchmakingStatusDto(
      inQueue: true,
      mode: .ranked,
      queuedAt: now,
    );
    expect(
      MatchmakingStatusDto.fromJson(status.toJson()).mode,
      equals(QueueMode.ranked),
    );

    final summary = ReplaySummaryDto(
      matchId: 'm-1',
      p1Handle: 'Alice',
      p2Handle: 'Bob',
      winnerSeat: .p1,
      endReason: .zeroLifeDamage,
      actionCount: 18,
      startedAt: now,
      endedAt: now,
    );
    expect(
      ReplaySummaryDto.fromJson(summary.toJson()).endReason,
      equals(EndReason.zeroLifeDamage),
    );
  });

  test('Leaderboard, live match, and active match DTOs round-trip JSON', () {
    final now = DateTime.utc(2026, 12, 25, 10);
    const entry = LeaderboardEntryDto(
      rank: 1,
      accountId: 'acc-1',
      handle: 'CaptainOne',
      avatarSeed: 12,
      mmr: 1240,
      wins: 8,
      losses: 2,
    );
    expect(LeaderboardEntryDto.fromJson(entry.toJson()), equals(entry));

    const req = GetLeaderboardRequest(mode: .ranked, limit: 10);
    expect(GetLeaderboardRequest.fromJson(req.toJson()), equals(req));
    expect(
      GetLeaderboardRequest.fromJson(const {'mode': 'casual'}).limit,
      equals(25),
    );

    final board = LeaderboardResponse(mode: .ranked, entries: const [entry]);
    final decodedBoard = LeaderboardResponse.fromJson(board.toJson());
    expect(decodedBoard.mode, equals(QueueMode.ranked));
    expect(decodedBoard.entries, equals(const [entry]));

    final live = LiveMatchSummaryDto(
      matchId: 'm-live',
      mode: 'ranked',
      p1Handle: 'Alice',
      p2Handle: 'Bob',
      actionCount: 7,
      startedAt: now,
    );
    final decodedLiveList = LiveMatchListResponse.fromJson(
      LiveMatchListResponse(matches: [live]).toJson(),
    );
    expect(decodedLiveList.matches, equals([live]));

    final active = ActiveMatchSummaryDto(
      matchId: 'm-active',
      seat: .p2,
      mode: 'room',
      opponentHandle: 'Alice',
      startedAt: now,
    );
    expect(
      ActiveMatchResponse.fromJson(ActiveMatchResponse(match: active).toJson())
          .match,
      equals(active),
    );
    expect(
      ActiveMatchResponse.fromJson(const ActiveMatchResponse().toJson()).match,
      isNull,
    );
  });

  test('MatchEmote client and server messages round-trip JSON strictly', () {
    for (final emote in MatchEmote.values) {
      expect(MatchEmote.fromName(emote.name), equals(emote));
      final client = SendEmoteMessage(emote: emote);
      final decodedClient =
          MatchClientMessage.fromJson(client.toJson()) as SendEmoteMessage;
      expect(decodedClient.emote, equals(emote));

      final server = MatchEmoteMessage(
        seat: .p1,
        emote: emote,
        sentAtMs: 123456789,
      );
      final decodedServer =
          MatchServerMessage.fromJson(server.toJson()) as MatchEmoteMessage;
      expect(decodedServer.seat, equals(PlayerSeat.p1));
      expect(decodedServer.emote, equals(emote));
      expect(decodedServer.sentAtMs, equals(123456789));
    }
    expect(() => MatchEmote.fromName('unknown'), throwsArgumentError);
  });

  test('what the coach needs survives the wire', () {
    const ask = AskCoachMessage(sequence: 4);
    expect(MatchClientMessage.fromJson(ask.toJson()).toJson(), ask.toJson());
    for (final answer in [
      const CoachAnswerMessage(sequence: 4, failed: true),
      const CoachAnswerMessage(
        sequence: 4,
        advice: CoachAdvice(
          ideas: [
            CoachIdea(
              action: MulliganAction(keepHand: true),
              move: 'End the turn',
              chance: 0.5,
            ),
          ],
        ),
      ),
    ]) {
      final read = MatchServerMessage.fromJson(answer.toJson());
      expect(read, isA<CoachAnswerMessage>());
      expect(read.toJson(), answer.toJson());
    }
  });

  test('a server that says nothing about the coach has none', () {
    final room = RoomSummaryDto(
      id: 'r',
      code: 'ABCDEF',
      title: 'Room',
      visibility: .publicRoom,
      status: .waiting,
      hostHandle: 'Host',
      allowSpectators: true,
      createdAt: DateTime.utc(2026),
      allowCoach: true,
    );
    expect(RoomSummaryDto.fromJson(room.toJson()).allowCoach, isTrue);
    final old = room.toJson()..remove('allowCoach');
    expect(RoomSummaryDto.fromJson(old).allowCoach, isFalse);
    // An app from before does not say that it wants the coach out.
    const request = CreateRoomRequest(
      title: 'Room',
      visibility: .publicRoom,
      deckId: 'd',
      allowCoach: false,
    );
    expect(CreateRoomRequest.fromJson(request.toJson()).allowCoach, isFalse);
    expect(
      CreateRoomRequest.fromJson(request.toJson()..remove('allowCoach'))
          .allowCoach,
      isTrue,
    );
  });

  test('a room says its format, and apps from before ask for none', () {
    final room = RoomSummaryDto(
      id: 'r',
      code: 'ABCDEF',
      title: 'Room',
      visibility: .publicRoom,
      status: .waiting,
      hostHandle: 'Host',
      allowSpectators: true,
      createdAt: DateTime.utc(2026),
      formatId: 'extra',
    );
    expect(RoomSummaryDto.fromJson(room.toJson()).formatId, 'extra');
    final old = room.toJson()..remove('formatId');
    expect(RoomSummaryDto.fromJson(old).formatId, isNull);
    const request = CreateRoomRequest(
      title: 'Room',
      visibility: .publicRoom,
      deckId: 'd',
      formatId: 'extra',
    );
    expect(CreateRoomRequest.fromJson(request.toJson()).formatId, 'extra');
    expect(
      CreateRoomRequest.fromJson(request.toJson()..remove('formatId')).formatId,
      isNull,
    );
  });

  test('rematch messages survive the wire', () {
    expect(
      MatchClientMessage.fromJson(const AskForRematchMessage().toJson()),
      isA<AskForRematchMessage>(),
    );
    for (final message in const [
      MatchRematchMessage(
        asked: true,
        opponentAsked: false,
        opponentHere: true,
        wasRated: true,
      ),
      MatchRematchMessage(
        asked: false,
        opponentAsked: false,
        opponentHere: false,
        wasRated: false,
        nextMatchId: 'next',
        problem: 'No room.',
      ),
    ]) {
      expect(MatchServerMessage.fromJson(message.toJson()), message);
    }
  });

  test('who is online survives the way over the wire', () {
    final response = OnlinePlayersResponse(
      players: const [
        OnlinePlayerDto(
          accountId: 'a',
          handle: 'Ana',
          place: .table,
          opponentHandle: 'Ben',
          isYou: true,
        ),
        OnlinePlayerDto(accountId: 'b', handle: 'Ben', place: .voyage),
      ],
    );
    expect(
      OnlinePlayersResponse.fromJson(response.toJson()).players,
      response.players,
    );
    expect(response.players.last.toJson(), {
      'accountId': 'b',
      'handle': 'Ben',
      'place': 'voyage',
    });
    for (final place in PlayerPlace.values) {
      expect(
        PlayerPlaceMessage.fromJson(PlayerPlaceMessage(place).toJson()).place,
        place,
      );
    }
  });

  test('refuses a place that does not exist', () {
    expect(
      () => PlayerPlaceMessage.fromJson(const {'place': 'moon'}),
      throwsArgumentError,
    );
    expect(
      () => OnlinePlayerDto.fromJson(const {
        'accountId': 'a',
        'handle': 'Ana',
        'place': 'moon',
      }),
      throwsArgumentError,
    );
  });
}
