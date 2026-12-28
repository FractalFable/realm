import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();

  Map<String, Object?> hut({String path = 'M0 0L.5 -.25Z'}) => {
    'ground': '#336699',
    'shore': '#80FFFFFF',
    'air': 'snow',
    'shapes': [
      {'color': '#FF0000', 'path': path, 'stroke': 0.1, 'blur': 0.2},
    ],
  };

  Map<String, Object?> story(String id, {String? place}) => {
    'id': id,
    'title': id,
    'text': 'What now?',
    'place': ?place,
    'choices': [
      {'label': 'Nothing'},
    ],
  };

  VoyageEngine engineOf(Map<String, Object?> json) {
    final content = VoyageContent.fromJson(json);
    expect(content.problemWith(catalog), isNull);
    return VoyageEngine(catalog, content: content);
  }

  /// All places with an encounter in the first voyages of [engine].
  Iterable<VoyageRun> encounters(VoyageEngine engine) sync* {
    for (var seed = 1; seed <= 20; seed++) {
      final start = engine.start(
        seed: seed,
        leaderId: engine.startLeaders(seed).first.id,
      );
      for (final sea in [1, 2, 3]) {
        VoyageRun at(int row, int column) => start.movedTo(
          sea: sea,
          row: row,
          column: column,
          stop: const OnMap(),
        );
        for (final (row, places) in engine.mapOf(at(0, 0)).rows.indexed) {
          for (final (column, place) in places.indexed) {
            if (place == .encounter) {
              yield at(row, column);
            }
          }
        }
      }
    }
  }

  test('reads a picture', () {
    final picture = PlacePicture.fromJson(
      hut(path: 'M-1,1.5 L.5-.25Q0 0 .1 .2C0 0 1 1 -.5 .5 Z'),
      'hut',
    );
    expect(picture.ground, 0xFF336699);
    expect(picture.shore, 0x80FFFFFF);
    expect(picture.air, PlaceAir.snow);
    final shape = picture.shapes.single;
    expect((shape.color, shape.stroke, shape.blur), (0xFFFF0000, 0.1, 0.2));
    expect(shape.path.map((step) => step.kind).join(), 'MLQCZ');
    expect(shape.path.map((step) => step.points), [
      [-1, 1.5],
      [0.5, -0.25],
      [0, 0, 0.1, 0.2],
      [0, 0, 1, 1, -0.5, 0.5],
      <double>[],
    ]);

    final plain = PlacePicture.fromJson(const {'ground': '#000000'}, 'sea');
    expect(plain.shapes, isEmpty);
    expect(PlacePicture.fromJson(hut()..remove('ground'), '').ground, isNull);
    expect(plain.air, PlaceAir.clear);
  });

  test('says where a mistake in a picture is', () {
    void refuses(Map<String, Object?>? json, String message) => expect(
      () => VoyageContent.fromJson({
        'places': {'Hut': json},
      }),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          allOf(contains('voyage.places.Hut'), contains(message)),
        ),
      ),
      reason: message,
    );

    for (final (path, message) in const [
      ('', '"path"'),
      ('M0 0', 'no outline'),
      ('L0 0L1 1', 'no M at the start'),
      ('0 0L1 1', 'no M at the start'),
      ('M0 0L1', 'L needs 2 numbers'),
      ('M0 0L1 1 1', 'L needs 2 numbers'),
      ('M0 0Q1 1Z', 'Q needs 4 numbers'),
      ('M0 0L1 1Z1', 'Z needs 0 numbers'),
      ('M0 0L1 1.6', 'beyond 1.5'),
      ('M0 0l1 1', 'something unknown'),
      ('M0 0L1 1A', 'something unknown'),
      ('M0 0L1e1 1', 'something unknown'),
    ]) {
      refuses(hut(path: path), message);
    }
    for (final empty in [
      null,
      <String, Object?>{},
      <String, Object?>{'shapes': <Object>[], 'air': 'fog'},
    ]) {
      refuses(empty, 'nothing to see');
    }
    refuses(hut()..['ground'] = 'green', '"ground"');
    refuses(hut()..['shore'] = '#FFF', '"shore"');
    refuses(hut()..['air'] = 'soup', '"air"');
    refuses(hut()..['sky'] = 'red', 'unknown key "sky"');
    for (final (key, value) in const [
      ('stroke', -1),
      ('stroke', 'wide'),
      ('blur', 2),
      ('color', 7),
      ('fill', true),
    ]) {
      final json = hut();
      ((json['shapes']! as List).single as Map<String, Object?>)[key] = value;
      refuses(json, '"$key"');
    }
  });

  test('an encounter happens where the pack says', () {
    final engine = engineOf({
      'encounters': [
        for (var i = 0; i < 30; i++)
          story('story$i', place: i.isEven ? 'Hut $i' : null),
      ],
      'places': {for (var i = 0; i < 30; i += 2) 'Hut $i': hut()},
    });
    var withPlace = 0;
    var without = 0;
    final seen = <(int, int, int)>{};
    for (final run in encounters(engine)) {
      final names = engine.islandsOf(run);
      final all = names.expand((row) => row).toList();
      expect(all.toSet(), hasLength(all.length));
      final picture = engine.pictureAt(run);
      if (!seen.add((run.seed, run.sea, run.row))) {
        // A second island with the same story: one name, but the same picture.
        continue;
      }
      if (names[run.row][run.column!] case final name
          when name.startsWith('Hut')) {
        expect(picture, same(engine.content.places[name]));
        withPlace++;
      } else {
        expect(picture, isNull);
        without++;
      }
    }
    expect(withPlace, greaterThan(10));
    expect(without, greaterThan(10));
  });

  test('who lives on an island comes before a story there', () {
    final engine = engineOf({
      'opponents': [
        {
          'id': 'boss',
          'name': 'Boss',
          'leaderId': VoyageEngine(catalog).leaders.first.id,
          'kind': 'boss',
          'island': 'Hut',
        },
      ],
      'encounters': [story('visit', place: 'Hut')],
      'places': {'Hut': hut()},
    });
    for (final run in encounters(engine)) {
      final names = engine.islandsOf(run);
      expect(names.last, ['Hut']);
      expect(names.expand((row) => row).where((n) => n == 'Hut'), hasLength(1));
      // The story still shows where it happens.
      expect(engine.pictureAt(run), same(engine.content.places['Hut']));
    }
  });

  test('a story at a place that nobody has drawn looks like its island', () {
    final engine = engineOf({
      'seas': [
        {
          'name': 'Sea',
          'islands': [for (var i = 0; i < 24; i++) 'Isle $i'],
        },
      ],
      'encounters': [story('visit', place: 'Nowhere')],
      'places': {for (var i = 0; i < 24; i++) 'Isle $i ': hut()},
    });
    var others = 0;
    for (final run in encounters(engine)) {
      final name = engine.islandsOf(run)[run.row][run.column!];
      expect(engine.pictureAt(run), same(engine.content.places[name]));
      if (name.startsWith('Isle')) {
        expect(engine.pictureAt(run), isNotNull);
        others++;
      }
    }
    expect(others, greaterThan(3));
  });

  test('an island without a picture, and no island at all', () {
    final engine = VoyageEngine(catalog);
    expect(engine.pictureAt(encounters(engine).first), isNull);
    expect(
      engine.pictureAt(
        engine.start(seed: 1, leaderId: engine.startLeaders(1).first.id),
      ),
      isNull,
    );
  });
}
