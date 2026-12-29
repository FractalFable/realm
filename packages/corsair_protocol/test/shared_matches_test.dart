import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

void main() {
  Map<String, Object?> sent(Map<String, Object?> json) =>
      jsonDecode(jsonEncode(json)) as Map<String, Object?>;

  test('an ID of a shared match has a path of its own', () {
    final id = newSharedMatchId();
    expect(isSharedMatchId(id), isTrue);
    expect(newSharedMatchId(), isNot(id));
    expect(isSharedMatchId('shared-../../x'), isFalse);
    expect(isSharedMatchId('$id/x'), isFalse);
    expect(matchWebSocketPath(id), '/api/v1/shared-matches/$id/ws');
    expect(matchWebSocketPath('m1'), '/api/v1/matches/m1/ws');
  });

  test('the setup keeps upgraded cards as a screen shows them', () {
    final catalog = buildDefaultCorsairCatalog();
    final card = catalog.byId.values.firstWhere((c) => c.type == .character);
    final custom = card.asCustom(pictured: card);
    final upgraded = upgradedCard(custom, const [
      CardUpgrade(id: 'power', name: 'Sharper', text: '+1000.', power: 1000),
    ]);
    final setup = SharedMatchSetup.fromJson(
      sent(
        SharedMatchSetup(
          matchId: newSharedMatchId(),
          mode: .voyage,
          opponentHandle: 'Bot',
          cards: [upgraded],
          treasures: const {
            .p2: [Treasure(id: 't', name: 'T', text: 'x', isRare: true)],
            .p1: [],
          },
        ).toJson(),
      ),
    );
    final read = setup.cards.single;
    expect(read.toWholeJson(), upgraded.toWholeJson());
    expect(read.upgradeNotes, upgraded.upgradeNotes);
    expect(read.changes!.before!.power, card.power);
    expect(read.changes!.pictured!.id, card.id);
    expect(read.changes!.isBare, isFalse);
    final art = card.asCustom(isBare: true);
    expect(
      CardDefinition.fromWholeJson(sent(art.toWholeJson())).changes!.isBare,
      isTrue,
    );
    expect(setup.treasures.keys, [PlayerSeat.p2]);
    expect(setup.treasures[PlayerSeat.p2]!.single.isRare, isTrue);

    final known = catalog.withMissing([read, custom]);
    expect(known[upgraded.id], same(read));
    expect(known[card.id], same(card), reason: 'Its own card stays.');
    expect(known.imageUriFor(read), catalog.imageUriFor(card));
  });

  test('a setup that is too much or not known is refused', () {
    final good = {
      'matchId': newSharedMatchId(),
      'mode': 'arena',
      'opponentHandle': 'Bot',
    };
    expect(SharedMatchSetup.fromJson(good).mode, SharedMatchMode.arena);
    for (final bad in <Map<String, Object?>>[
      {...good, 'mode': 'chess'},
      {...good, 'matchId': 'solo_7'},
      {...good, 'opponentHandle': ' '},
      {...good, 'opponentHandle': 'x' * 81},
      {...good, 'cards': List.filled(201, <String, Object?>{})},
    ]) {
      expect(() => SharedMatchSetup.fromJson(bad), throwsArgumentError);
    }
    expect(
      () =>
          ShareMessage.fromJson(const {'type': 'progress', 'actionCount': -1}),
      throwsArgumentError,
    );
    expect(() => ShareMessage.fromJson(const {}), throwsArgumentError);
  });

  test('messages survive the way', () {
    expect(
      MatchServerMessage.fromJson(sent(const MatchClosedMessage().toJson())),
      isA<MatchClosedMessage>(),
    );
    expect(
      ShareMessage.fromJson(sent(const ShareEndMessage().toJson())),
      isA<ShareEndMessage>(),
    );
    expect(
      WatchersMessage.fromJson(sent(const WatchersMessage(3).toJson())).count,
      3,
    );
  });
}
