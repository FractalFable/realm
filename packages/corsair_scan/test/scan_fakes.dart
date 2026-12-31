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
