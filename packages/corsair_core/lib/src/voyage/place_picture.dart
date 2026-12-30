import 'package:meta/meta.dart';

import 'voyage_json.dart';

/// What is in the air around a place, seen from close by.
enum PlaceAir {
  /// Nothing.
  clear,

  /// Falling snow.
  snow,

  /// Banks of fog.
  fog,

  /// Dark clouds, rain, and lightning.
  storm,

  /// Rising soap bubbles.
  bubbles,

  /// Petals in the wind.
  petals,

  /// Sparks from a fire.
  embers,
}

/// One step along the outline of a [PlaceShape]. `points` has an x and a y for
/// each point: one for `M` (go there) and `L` (a line), two for `Q` and three for
/// `C` (curves, with where they end last), none for `Z` (back to the start).
typedef PathStep = ({String kind, List<double> points});

/// One patch of color in a [PlacePicture], or in the picture of a treasure.
@immutable
class PlaceShape {
  /// Creates a [PlaceShape].
  const PlaceShape({
    required this.color,
    required this.path,
    this.stroke = 0,
    this.blur = 0,
  });

  /// Creates a [PlaceShape] whose outline is written as in a pack file.
  PlaceShape.written(this.color, String path, {this.stroke = 0, this.blur = 0})
    : path = _pathOf(path, 'picture');

  /// Reads a shape from a pack file.
  factory PlaceShape.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'color', 'path', 'stroke', 'blur', //
    });
    return PlaceShape(
      color: read.color('color'),
      path: _pathOf(read.text('path'), where),
      stroke: read.size('stroke'),
      blur: read.size('blur'),
    );
  }

  /// As 0xAARRGGBB.
  final int color;

  /// The outline, in a square from -1 to 1 with y going down.
  final List<PathStep> path;

  /// How wide a line along the [path] is, or 0 if the shape is filled.
  final double stroke;

  /// How soft the edge is.
  final double blur;

  /// A picture can go a little beyond its square, but not over its neighbors.
  static const double _reach = 1.5;

  static final _token = RegExp(r'[MLQCZ]|-?\d*\.?\d+');
  static final _between = RegExp(r'^[ ,]*$');

  static List<PathStep> _pathOf(String text, String where) {
    Never wrong(String what) =>
        throw FormatException('$where: "path": $what in "$text"');
    final steps = <PathStep>[];
    var end = 0;
    void close() {
      if (steps.lastOrNull case (:final kind, :final points)?) {
        final needed = switch (kind) {
          'M' || 'L' => 2,
          'Q' => 4,
          'C' => 6,
          _ => 0,
        };
        if (points.length != needed) {
          wrong('$kind needs $needed numbers');
        }
      }
    }

    for (final match in _token.allMatches(text)) {
      if (!_between.hasMatch(text.substring(end, match.start))) {
        wrong('something unknown');
      }
      end = match.end;
      final token = match[0]!;
      if (double.tryParse(token) case final number?) {
        if (steps.isEmpty) {
          wrong('no M at the start');
        }
        if (number.abs() > _reach) {
          wrong('a number beyond $_reach');
        }
        steps.last.points.add(number);
      } else {
        close();
        if (steps.isEmpty && token != 'M') {
          wrong('no M at the start');
        }
        steps.add((kind: token, points: []));
      }
    }
    close();
    if (!_between.hasMatch(text.substring(end))) {
      wrong('something unknown');
    }
    if (steps.length < 2) {
      wrong('no outline');
    }
    return List.unmodifiable(steps);
  }
}

/// How a place looks, drawn with a few simple shapes. A pack has one for each
/// island or story that people know.
@immutable
class PlacePicture {
  /// Creates a [PlacePicture].
  const PlacePicture({
    this.shapes = const [],
    this.ground,
    this.shore = 0xFFF1DDA4,
    this.air = .clear,
  });

  /// Reads a picture from a pack file.
  factory PlacePicture.fromJson(Map<String, Object?> json, String where) {
    final read = VoyageReader(json, where, const {
      'shapes', 'ground', 'shore', 'air', //
    });
    if (json['ground'] == null && read.objects('shapes').isEmpty) {
      throw FormatException('$where: nothing to see, no "ground" or "shapes"');
    }
    return PlacePicture(
      shapes: List.unmodifiable([
        for (final (index, shape) in read.objects('shapes').indexed)
          PlaceShape.fromJson(shape, '$where.shapes[$index]'),
      ]),
      ground: json['ground'] == null ? null : read.color('ground'),
      shore: json['shore'] == null ? 0xFFF1DDA4 : read.color('shore'),
      air: read.choice('air', PlaceAir.values, .clear),
    );
  }

  /// From the back to the front, on top of the land.
  final List<PlaceShape> shapes;

  /// The color of the land as 0xAARRGGBB, or `null` if there is only what the
  /// [shapes] show, such as a ship.
  final int? ground;

  /// The color of the beach around the land.
  final int shore;

  /// What is in the air.
  final PlaceAir air;
}
