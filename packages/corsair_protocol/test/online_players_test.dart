import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

void main() {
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
