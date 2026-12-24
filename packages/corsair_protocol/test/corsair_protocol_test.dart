import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('CorsairConfigDto round-trips JSON cleanly', () {
    const dto = CorsairConfigDto(
      registrationMode: .open,
      cardPackUrl: 'https://cards.example.com/pack.json',
      packVersion: '1.0.0',
    );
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
}
