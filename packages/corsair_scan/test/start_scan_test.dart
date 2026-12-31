import 'dart:typed_data';

import 'package:corsair_scan/src/reading/scan_job.dart';
import 'package:corsair_scan/src/reading/start_scan.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('gives nothing any more once it is stopped', () async {
    final scan = startScan(job(width: 1500));
    var isDone = false;
    scan.cards.whenComplete(() => isDone = true).ignore();
    scan.stop();
    await startScan(job()).cards;
    expect(isDone, isFalse);
  });
}
