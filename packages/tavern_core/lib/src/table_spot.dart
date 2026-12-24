import 'package:meta/meta.dart';

/// How many cells the floor plan of each zone is wide. How large a cell is in
/// the room is up to the venue.
const planColumns = 24;

/// How many cells the floor plan of each zone is high.
const planRows = 16;

/// The fewest cells that a table is wide or high.
const minTableSize = 2;

/// The most cells that a table is wide or high.
const maxTableSize = 8;

/// What a table looks like from above.
enum TableShape {
  /// Has corners.
  rectangle,

  /// A circle, or an oval if it is wider than high.
  round;

  /// Parses a [TableShape] from its [name].
  static TableShape fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'shape', 'Unknown TableShape.'));
}

/// Where a table stands on the floor plan of its zone, in cells.
///
/// Two tables may overlap: that is only a drawing, and better than a plan that
/// cannot be saved.
@immutable
class const TableSpot({
  /// The left edge, counted from 0.
  required final int x,

  /// The top edge, counted from 0.
  required final int y,
  final int width = 3,
  final int height = 3,
  final TableShape shape = .rectangle,
}) {
  /// Whether it has a size that is allowed, and all of it is on the plan.
  bool get isOnPlan =>
      _isSize(width) &&
      _isSize(height) &&
      x >= 0 &&
      y >= 0 &&
      x <= planColumns - width &&
      y <= planRows - height;

  static bool _isSize(int size) => size >= minTableSize && size <= maxTableSize;

  /// Whether some cell belongs to both.
  bool overlaps(TableSpot other) =>
      x < other.x + other.width &&
      other.x < x + width &&
      y < other.y + other.height &&
      other.y < y + height;

  /// The nearest spot that [isOnPlan].
  TableSpot get onPlan {
    final width = this.width.clamp(minTableSize, maxTableSize);
    final height = this.height.clamp(minTableSize, maxTableSize);
    return TableSpot(
      x: x.clamp(0, planColumns - width),
      y: y.clamp(0, planRows - height),
      width: width,
      height: height,
      shape: shape,
    );
  }

  /// Copies this spot with some values replaced.
  TableSpot copyWith({
    int? x,
    int? y,
    int? width,
    int? height,
    TableShape? shape,
  }) => TableSpot(
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    shape: shape ?? this.shape,
  );

  /// Where to put one more table next to the [taken] spots: the first gap, row
  /// by row, with a free cell around it. If the plan is full, the top left.
  static TableSpot firstFree(Iterable<TableSpot> taken) {
    const size = 3;
    for (var y = 1; y + size < planRows; y++) {
      for (var x = 1; x + size < planColumns; x++) {
        final withMargin = TableSpot(
          x: x - 1,
          y: y - 1,
          width: size + 2,
          height: size + 2,
        );
        if (!taken.any(withMargin.overlaps)) {
          return TableSpot(x: x, y: y);
        }
      }
    }
    return const TableSpot(x: 0, y: 0);
  }

  @override
  bool operator ==(Object other) =>
      other is TableSpot &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height &&
      other.shape == shape;

  @override
  int get hashCode => Object.hash(x, y, width, height, shape);

  @override
  String toString() => 'TableSpot($x, $y, $width x $height, ${shape.name})';
}
