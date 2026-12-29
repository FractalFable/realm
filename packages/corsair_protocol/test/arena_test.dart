import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _sent(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('the arena survives the wire, but the seed stays behind', () {
    final arena = OnlineArenaDto(
      run: OnlineArenaRunDto(
        id: 'run-1',
        run: ArenaRun(
          seed: 4711,
          leaderId: 'EX01-001',
          deck: const {'EX01-003': 2},
          steps: 1,
          wins: 2,
        ),
        cardIds: const ['EX01-003', 'EX01-004'],
        tier: .superRare,
      ),
      best: 5,
      waitedMs: 4000,
      matchId: 'match-1',
    );
    final json = _sent(arena.toJson());
    expect(jsonEncode(json), isNot(contains('4711')));
    final back = OnlineArenaDto.fromJson(json);
    expect(back.toJson(), arena.toJson());
    expect((back.run!.run.seed, back.run!.run.wins), (0, 2));

    final none = OnlineArenaDto.fromJson(
      _sent(const OnlineArenaDto(isLost: true).toJson()),
    );
    expect((none.run, none.waitedMs, none.isLost), (null, null, true));
  });

  test('a tier that nobody knows is refused', () {
    final json = OnlineArenaRunDto(id: 'a', run: ArenaRun(seed: 1)).toJson();
    expect(
      () => OnlineArenaRunDto.fromJson(_sent({...json, 'tier': 'mythic'})),
      throwsArgumentError,
    );
  });

  test('a step says which offer it is for', () {
    const request = ArenaStepRequest(
      runId: 'run-1',
      seen: 3,
      step: TradeArenaCard(takes: 'EX01-003', gives: 'EX01-004'),
    );
    final back = ArenaStepRequest.fromJson(_sent(request.toJson()));
    expect(back.toJson(), request.toJson());
    expect(
      () => ArenaStepRequest.fromJson(_sent(request.toJson()..['seen'] = '3')),
      throwsA(isA<TypeError>()),
    );
  });
}
