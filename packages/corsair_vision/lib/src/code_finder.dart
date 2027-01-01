import 'dart:math' as math;
import 'dart:typed_data';

import 'raster.dart';

/// Finds QR codes, which are as large as a card in some pictures of decks. Each
/// has a dark square in a ring in three of its corners.
class const CodeFinder(final Raster _picture) {
  /// Where each code in the picture is.
  List<Area> find() {
    final corners = _corners();
    final codes = <Area>[];
    for (final at in corners) {
      for (final right in corners) {
        for (final below in corners) {
          final across = right.x - at.x;
          final down = below.y - at.y;
          final unit = (at.unit + right.unit + below.unit) / 3;
          // The smallest code has 14 units between the middles of its corners.
          if (across > unit * 11 &&
              (across - down).abs() < across * 0.1 &&
              (right.y - at.y).abs() < unit * 2 &&
              (below.x - at.x).abs() < unit * 2 &&
              math.max(right.unit, below.unit) < at.unit * 1.5 &&
              math.min(right.unit, below.unit) > at.unit / 1.5) {
            // From the outer edges of the corners, without the white around.
            codes.add(
              Area(
                at.x - unit * 3.5,
                at.y - unit * 3.5,
                across + unit * 7,
                down + unit * 7,
              ),
            );
          }
        }
      }
    }
    return codes;
  }

  /// The middles of the squares, and how wide a unit of the code is there.
  List<_Corner> _corners() {
    final Raster(:width, :height, :light) = _picture;
    final found = <({double x, double y, double unit, int rows})>[];
    final ends = Int32List(6);
    for (var y = 0; y < height; y++) {
      final row = y * width;
      var count = 0;
      var isDark = false;
      for (var x = 0; x <= width; x++) {
        final now = x < width && light[row + x] < _middle;
        if (now == isDark) continue;
        isDark = now;
        // The last six changes, which are the ends of five runs.
        for (var i = 0; i < 5; i++) {
          ends[i] = ends[i + 1];
        }
        ends[5] = x;
        if (++count < 6 || now) continue;
        final across = _unitOf([
          for (var i = 0; i < 5; i++) ends[i + 1] - ends[i],
        ]);
        if (across == null) continue;
        final middle = (ends[2] + ends[3]) ~/ 2;
        final down = _below(middle, y, across);
        if (down == null) continue;
        final at = found.indexWhere(
          (o) =>
              (o.x - middle).abs() < across * 2 &&
              (o.y - down.y).abs() < across * 2,
        );
        final corner = (
          x: (ends[2] + ends[3]) / 2,
          y: down.y,
          unit: (across + down.unit) / 2,
          rows: 1,
        );
        if (at < 0) {
          // Noise looks like a corner here and there, but not in many rows.
          if (found.length >= _most) {
            found.removeWhere((o) => o.rows < o.unit && o.y < y - o.unit * 7);
            if (found.length >= _most) continue;
          }
          found.add(corner);
        } else {
          final old = found[at];
          found[at] = (x: old.x, y: old.y, unit: old.unit, rows: old.rows + 1);
        }
      }
    }
    return [
      for (final (:x, :y, :unit, :rows) in found)
        if (rows >= unit) (x: x, y: y, unit: unit),
    ];
  }

  static const _middle = 128;

  /// All of them are compared with each other, so there must not be thousands.
  static const _most = 60;

  /// The width of a unit if [runs] are 1, 1, 3, 1, and 1 units long.
  static double? _unitOf(List<int> runs) {
    final unit = runs.fold(0, (sum, run) => sum + run) / 7;
    if (unit < 1) return null;
    final off = unit * 0.5 + 0.5;
    for (final (i, run) in runs.indexed) {
      if ((run - (i == 2 ? 3 : 1) * unit).abs() > off) return null;
    }
    return unit;
  }

  /// The middle of the square above and below [y], if it is one there too.
  ({double y, double unit})? _below(int x, int y, double unit) {
    final Raster(:width, :height, :light) = _picture;
    bool isDark(int y) => light[y * width + x] < _middle;
    final runs = List.filled(5, 0);
    final most = unit * 5;
    var top = y;
    for (var run = 2; run >= 0; run--) {
      while (top >= 0 && isDark(top) == run.isEven && runs[run] <= most) {
        runs[run]++;
        top--;
      }
    }
    final above = runs[2];
    var bottom = y + 1;
    for (var run = 2; run < 5; run++) {
      while (bottom < height &&
          isDark(bottom) == run.isEven &&
          runs[run] <= most) {
        runs[run]++;
        bottom++;
      }
    }
    final down = _unitOf(runs);
    if (down == null || (down - unit).abs() > unit * 0.4 + 0.3) return null;
    return (y: y - above + 1 + runs[2] / 2, unit: down);
  }
}

typedef _Corner = ({double x, double y, double unit});
