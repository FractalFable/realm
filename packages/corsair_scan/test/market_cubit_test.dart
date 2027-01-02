import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_scan/src/market/market_comparison.dart';
import 'package:corsair_scan/src/market/market_state.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter_test/flutter_test.dart';

import 'scan_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = buildDefaultCorsairCatalog();
  late FakeMarketScans scans;
  late MarketCubit cubit;

  setUp(() {
    scans = FakeMarketScans();
    cubit = MarketCubit(startScan: scans.start);
  });
  tearDown(() => cubit.close());

  /// A picture that is like no other [number].
  Future<Uint8List> file(int number) => pictureFile(
    40 + number,
    60,
    (canvas) => canvas.drawCircle(const ui.Offset(9, 9), 5, ui.Paint()),
  );

  Future<void> until(bool Function() isSo) async {
    for (var i = 0; i < 400 && !isSo(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(isSo(), isTrue);
  }

  Future<void> add(int number, MarketPage? page) async {
    final count = scans.started.length;
    cubit.add(await file(number), catalog);
    await until(() => scans.started.length > count);
    scans.started.last.answer.complete(page);
    await until(() => cubit.state.shots.every((shot) => shot is! ShotReading));
  }

  List<MarketGroup> groups() => cubit.groups;

  test('keeps the order in which the player added them', () async {
    cubit
      ..add(await file(0), catalog)
      ..add(await file(1), catalog);
    await until(() => scans.started.isNotEmpty);
    expect(scans.started.first.job.isMarket, isTrue);
    // Each one may start late, and the second is done first where both run.
    final pages = {
      40: marketPage(.order, [marketRow('A', 1)]),
      41: marketPage(.wants, [marketRow('A', 3)]),
    };
    for (var i = 0; i < 2; i++) {
      await until(() => scans.started.any((scan) => !scan.answer.isCompleted));
      final scan = scans.started.lastWhere((s) => !s.answer.isCompleted);
      scan.answer.complete(pages[scan.job.width]);
      await Future<void>.delayed(Duration.zero);
    }
    await until(() => groups().length == 2);
    expect([for (final group in groups()) group.copies], [1, 3]);
  });

  test('says what is no use, and why', () async {
    cubit
      ..add(null, catalog)
      ..add(Uint8List.fromList([1, 2, 3]), catalog);
    await until(() => cubit.state.shots.every((shot) => shot is ShotFailed));
    await add(0, null);
    expect(cubit.state.shots, hasLength(3));
    final last = cubit.state.shots.last as ShotFailed;
    expect(last.problem, contains('No order and no wants list'));

    // After that, the same file can be tried again. One that worked cannot.
    final page = marketPage(.order, [marketRow('A', 1)]);
    await add(0, page);
    cubit.add(await file(0), catalog);
    expect(
      (cubit.state.shots.last as ShotFailed).problem,
      'This screenshot is here already.',
    );
    expect(groups().single.copies, 1);
  });

  test('goes on with the others when one fails', () async {
    cubit.add(await file(0), catalog);
    await until(() => scans.started.isNotEmpty);
    scans.started.single.answer.completeError(StateError('lost'));
    await until(() => cubit.state.shots.single is ShotFailed);
    await add(1, marketPage(.order, [marketRow('A', 1)]));
    expect(groups(), hasLength(1));
  });

  test('an answer that comes after the end changes nothing', () async {
    cubit.add(await file(0), catalog);
    await until(() => scans.started.isNotEmpty);
    cubit.clear();
    expect(scans.stopped, 1);
    scans.started.single.answer.complete(
      marketPage(.order, [marketRow('A', 1)]),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cubit.state.shots, isEmpty);
  });

  test('a correction counts once for a row in two screenshots', () async {
    final double = marketRow('A', 2, doubts: {.copies});
    await add(0, marketPage(.wants, [marketRow('B', 1), double], stated: 6));
    await add(
      1,
      marketPage(.wants, [double, marketRow('C', 1)], isStart: false),
    );
    final placed = groups().single.rows[1];
    cubit.correct(placed.place, marketRow('A', 4));
    expect(groups().single.copies, 6);
    expect(groups().single.isSure, isTrue);
    cubit.correct(groups().single.rows[1].place, null);
    expect([for (final p in groups().single.rows) p.row.cardId], ['B', 'C']);
    cubit.addRow(groups().single, marketRow('D', 4));
    expect(groups().single.copies, 6);
  });

  test('lists can change places, with all of their screenshots', () async {
    await add(0, marketPage(.wants, [marketRow('A', 1)]));
    await add(1, marketPage(.wants, [marketRow('A', 2)]));
    await add(2, marketPage(.wants, [marketRow('B', 3)], isStart: false));
    final [first, second] = groups();
    cubit.moveBefore(second, first);
    expect([for (final group in groups()) group.copies], [5, 1]);
    cubit.remove(groups().first.shots);
    expect(groups().single.copies, 1);
  });

  test('a correction is for every screenshot with the row', () async {
    final rows = [for (final id in 'ABCDE'.split('')) marketRow(id, 2)];
    await add(0, marketPage(.order, rows.sublist(0, 3), stated: 10));
    await add(1, marketPage(.order, rows.sublist(1, 4), isStart: false));
    await add(2, marketPage(.order, rows.sublist(2), isStart: false));
    expect(groups().single.copies, 10);
    // C is in all three.
    cubit.correct(groups().single.rows[2].place, marketRow('C', 1));
    expect(
      [for (final p in groups().single.rows) p.row.copies],
      [2, 2, 1, 2, 2],
    );
  });

  test('an added row does not keep the next screenshot from fitting', () async {
    await add(
      0,
      marketPage(.order, [marketRow('A', 1), marketRow('B', 2)], stated: 7),
    );
    cubit.addRow(groups().single, marketRow('D', 1));
    await add(
      1,
      marketPage(.order, [
        marketRow('B', 2),
        marketRow('C', 3),
      ], isStart: false),
    );
    expect(
      [for (final p in groups().single.rows) p.row.cardId],
      ['A', 'B', 'C', 'D'],
    );
    expect(groups().single.isSure, isTrue);
    cubit.correct(groups().single.rows.last.place, null);
    expect(groups().single.copies, 6);
  });

  test(
    'a list whose top is cut off stays one when another passes it',
    () async {
      await add(0, marketPage(.wants, [marketRow('A', 1)], isStart: false));
      await add(1, marketPage(.wants, [marketRow('B', 2)]));
      final [first, second] = groups();
      cubit.moveBefore(second, first);
      expect([for (final group in groups()) group.copies], [2, 1]);
    },
  );
}
