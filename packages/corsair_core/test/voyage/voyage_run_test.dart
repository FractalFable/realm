import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  test('every place on every map can be reached and left', () {
    for (var seed = 0; seed < 200; seed++) {
      final map = VoyageMap.of(seed: seed, sea: 1 + seed % voyageSeas);
      expect(map.rows, hasLength(VoyageMap.length));
      expect(map.rows.last, [VoyagePlace.boss]);
      for (var row = 1; row < map.rows.length; row++) {
        final reached = <int>{};
        for (var from = 0; from < map.rows[row - 1].length; from++) {
          final next = map.nextFrom(row, from);
          expect(next, isNotEmpty);
          reached.addAll(next);
        }
        expect(reached, hasLength(map.rows[row].length));
      }
    }
  });

  test('a map follows from its seed and its sea', () {
    List<List<VoyagePlace>> rows(int seed, int sea) =>
        VoyageMap.of(seed: seed, sea: sea).rows;
    expect(rows(5, 1), rows(5, 1));
    expect(rows(5, 1), isNot(rows(5, 2)));
    expect(rows(5, 1), isNot(rows(6, 1)));
  });

  test('a run can be kept at every stop', () {
    const stops = <VoyageStop>[
      OnMap(),
      BeforeFight(lost: 2),
      AtReward(gold: 20, cards: ['A-1'], treasures: ['gem']),
      AtMarket(cards: ['A-1'], treasures: [], hasUpgrade: false),
      AtHarbor(),
      AtEncounter('fog'),
      AfterEncounter(['You get 10 gold.']),
      VoyageOver(hasWon: true),
    ];
    for (final stop in stops) {
      final run = VoyageRun(
        seed: 7,
        leaderId: 'L-1',
        deck: const {'A-1': 2, 'A-2': 30},
        upgrades: const {
          'A-1': ['power', 'power'],
        },
        treasures: const ['gem'],
        lives: 2,
        gold: 35,
        sea: 2,
        row: 3,
        column: 1,
        stop: stop,
        wins: 9,
      );
      final json = jsonEncode(run.toJson());
      final again = VoyageRun.fromJson(
        jsonDecode(json) as Map<String, Object?>,
      );
      expect(again.stop.runtimeType, stop.runtimeType);
      expect(jsonEncode(again.toJson()), json);
    }
    expect(
      () => VoyageStop.fromJson(const {'kind': 'moon'}),
      throwsFormatException,
    );
  });
}
