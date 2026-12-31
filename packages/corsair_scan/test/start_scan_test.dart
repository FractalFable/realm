import 'dart:typed_data';

import 'package:corsair_scan/src/reading/scan_job.dart';
import 'package:corsair_scan/src/reading/start_scan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_web_worker/background.dart';

void main() {
  ScanJob job({int width = 40, String cards = '[["EX01-001","A",false,[]]]'}) =>
      ScanJob(
        width: width,
        height: 40,
        rgba: Uint8List(width * 40 * 4),
        cards: cards,
        deckSize: 50,
        prints: null,
      );

  test('gives what it found, also if that is nothing', () async {
    expect(await startScan(job()).cards, isEmpty);
  });

  test('says so when the isolate breaks', () {
    expect(startScan(job(cards: 'no JSON')).cards, throwsStateError);
  });

  test('fails once it is stopped', () async {
    final scan = startScan(job(width: 1500));
    final fails = expectLater(scan.cards, throwsA(isA<BackgroundLost>()));
    scan.stop();
    await fails;
  });

  test('stays the same as text', () {
    for (final prints in [
      null,
      Uint8List.fromList([7, 8]),
    ]) {
      final before = ScanJob(
        width: 300,
        height: 200,
        rgba: Uint8List.fromList([
          for (var i = 0; i < 300 * 200 * 4; i++) i * 31 % 256,
        ]),
        cards: 'A "name"\nand another',
        deckSize: null,
        prints: prints,
      );
      final pieces = [...before.toPieces()];
      expect(pieces.length, greaterThan(4));
      final after = ScanJob.fromText(pieces.join());
      expect((after.width, after.height), (300, 200));
      expect(after.rgba, before.rgba);
      expect(after.cards, before.cards);
      expect(after.deckSize, isNull);
      expect(after.prints, prints);
    }
  });
}
