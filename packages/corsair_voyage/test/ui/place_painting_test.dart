import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:corsair_voyage/src/ui/encounter_scene.dart';
import 'package:corsair_voyage/src/ui/place_painting.dart';
import 'package:corsair_voyage/src/ui/sea_painting.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

const _size = 100;

/// The colors that [painter] leaves at [points] of a square of 100.
Future<List<Color>> _colorsOf(
  CustomPainter painter,
  List<(int, int)> points,
) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Size.square(_size.toDouble()));
  final picture = recorder.endRecording();
  final image = await picture.toImage(_size, _size);
  final bytes = (await image.toByteData())!;
  image.dispose();
  picture.dispose();
  return [
    for (final (x, y) in points)
      () {
        final rgba = bytes.getUint32((y * _size + x) * 4);
        return Color((rgba >> 8) | ((rgba & 0xFF) << 24));
      }(),
  ];
}

void main() {
  final red = PlacePicture.fromJson(const {
    'ground': '#0000FF',
    'air': 'fog',
    'shapes': [
      {'color': '#FF0000', 'path': 'M-.2 -.6L.2 -.6L.2 -.2L-.2 -.2Z'},
      {'color': '#00FF00', 'path': 'M-.6 -.5Q-.6 -.4 -.6 -.2', 'stroke': 0.1},
      {'color': '#FF00FF', 'path': 'M.5 -.4C.5 -.4 .7 -.4 .7 -.2Z'},
    ],
  }, 'red');
  const none = Color(0x00000000);

  testWidgets('an island is drawn as its picture says', (tester) async {
    await tester.runAsync(() async {
      IslandPainter island(PlacePicture? picture) => IslandPainter(
        place: .boss,
        seed: 1,
        light: const Color(0xFFFFFFFF),
        picture: picture,
      );
      const points = [(50, 30), (20, 32), (50, 65), (50, 2)];
      expect(await _colorsOf(island(red), points), const [
        Color(0xFFFF0000),
        Color(0xFF00FF00),
        Color(0xFF0000FF),
        none,
      ]);
      // Without land, there is only what the shapes show.
      final ship = PlacePicture(shapes: red.shapes);
      final [_, _, land, _] = await _colorsOf(island(ship), points);
      expect(land, none);
      expect(island(ship).shouldRepaint(island(red)), isTrue);
      expect(island(red).shouldRepaint(island(red)), isFalse);
    });
  });

  testWidgets('there is something in the air, and not in clear air', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final everywhere = [
        for (var x = 0; x < _size; x++)
          for (var y = 0; y < _size; y++) (x, y),
      ];
      for (final air in PlaceAir.values) {
        final colors = await _colorsOf(
          AirPainter(air: air, seed: 3),
          everywhere,
        );
        expect(
          colors.any((color) => color != none),
          air != .clear,
          reason: air.name,
        );
      }
    });
  });

  testWidgets('the map, a story, and what came of it show the picture', (
    tester,
  ) async {
    final engine = VoyageEngine(
      buildDefaultCorsairCatalog(),
      content: VoyageContent(
        encounters: const [
          VoyageEncounter(
            id: 'visit',
            title: 'A visit',
            text: 'What now?',
            place: 'Red Rock',
            choices: [EncounterChoice(label: 'Nothing')],
          ),
        ],
        places: {'Red Rock': red},
      ),
    );
    final start = engine.start(
      seed: 7,
      leaderId: engine.startLeaders(7).first.id,
    );
    final rows = engine.mapOf(start).rows;
    final row = rows.indexWhere(
      (places) => places.contains(VoyagePlace.encounter),
    );
    final column = rows[row].indexOf(.encounter);
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final (stop, count) in const [
      (OnMap(), 0),
      (AtEncounter('visit'), 1),
      (AfterEncounter(['Nothing.']), 1),
    ]) {
      final storage = MemoryAppStorage();
      VoyageStore(storage).save(
        stop is OnMap
            ? start
            : start.movedTo(sea: 1, row: row, column: column, stop: stop),
      );
      final cubit = VoyageCubit(
        engine: engine,
        store: VoyageStore(storage),
        newSeed: () => 7,
      );
      addTearDown(cubit.close);
      await tester.pumpWidget(
        RealmApp(
          key: UniqueKey(),
          title: 'Test',
          branding: AppBranding(name: 'Test', primaryColorArgb: 0xFF1D4ED8),
          home: RealmPage(
            child: BlocProvider.value(
              value: cubit,
              child: VoyageScreen(
                cardBuilder: (card) => Text(card.name),
                smallCardBuilder: (card) => const SizedBox(height: 100),
                onFight: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final painters = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter);
      expect(
        painters.whereType<IslandPainter>().where((p) => p.picture == red),
        hasLength(1),
        reason: '$stop',
      );
      expect(find.byType(EncounterScene), findsNWidgets(count));
      expect(
        painters.whereType<AirPainter>().where((p) => p.air == .fog),
        hasLength(count),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
