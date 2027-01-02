import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_vision/corsair_vision.dart';

/// Reads nothing: tests say what is in each picture, and when.
class FakeScans {
  final List<({ScanJob job, Completer<List<ReadCard>> answer})> started = [];
  int stopped = 0;

  RunningScan start(ScanJob job) {
    final answer = Completer<List<ReadCard>>();
    started.add((job: job, answer: answer));
    return (cards: answer.future, stop: () => stopped++);
  }
}

/// Like [FakeScans], for pages of Cardmarket.
class FakeMarketScans {
  final List<({ScanJob job, Completer<MarketPage?> answer})> started = [];
  int stopped = 0;

  RunningMarketScan start(ScanJob job) {
    final answer = Completer<MarketPage?>();
    started.add((job: job, answer: answer));
    return (page: answer.future, stop: () => stopped++);
  }
}

MarketRow marketRow(
  String? id,
  int copies, {
  int? version,
  int? cents,
  Set<MarketDoubt> doubts = const {},
}) => MarketRow(
  cardId: id,
  version: version,
  copies: copies,
  cents: cents,
  doubts: doubts,
  area: const Area(4, 4, 30, 8),
);

/// A page that says itself what its [rows] add up to, or [stated] instead.
MarketPage marketPage(
  MarketPageKind kind,
  List<MarketRow> rows, {
  bool isStart = true,
  int? stated,
}) => MarketPage(
  kind: kind,
  isStart: isStart,
  rows: rows,
  statedCopies: isStart
      ? stated ?? rows.fold<int>(0, (sum, row) => sum + row.copies)
      : null,
);

ReadCard readCard(
  String id, {
  int copies = 4,
  bool isCardSure = true,
  bool areCopiesSure = true,
  List<String> others = const [],
  Area area = const Area(4, 4, 20, 28),
}) => ReadCard(
  cardId: id,
  copies: copies,
  isCardSure: isCardSure,
  areCopiesSure: areCopiesSure,
  area: area,
  others: others,
);

/// The file of a picture that [draw] draws.
Future<Uint8List> pictureFile(
  int width,
  int height, [
  void Function(ui.Canvas canvas)? draw,
]) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..drawColor(const ui.Color(0xFFFFFFFF), .src);
  draw?.call(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: .png);
  image.dispose();
  picture.dispose();
  return Uint8List.sublistView(data!);
}
