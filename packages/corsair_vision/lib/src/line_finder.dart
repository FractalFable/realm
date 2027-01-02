import 'dart:math' as math;
import 'dart:typed_data';

import 'raster.dart';

/// Finds lines of printed text in a picture.
class LineFinder(
  final Raster _picture, {

  /// The most lines, and how long all of them together may be for each unit of
  /// their height.
  final int _mostLines = 400,
  final double _longest = 2500,
}) {
  static const _smallest = 6;
  static const _largest = 72;

  /// A list has far fewer of these. A photo of grass has more, and would take
  /// minutes.
  static const _mostLetters = 8000;

  /// The lines, from top to bottom. Where there is a wide gap, such as between
  /// the columns of a table, another one starts. Some may be no text at all.
  List<Area> find() {
    final found =
        [
            for (final isDark in const [true, false])
              ..._linesOf(_letters(_ink(isDark: isDark))),
          ]
          // Letters that are bright on dark also leave dark shapes between them. Text
          // on a sign counts, not the sign. But of a single digit and what is inside
          // it, the digit counts.
          ..sort((a, b) {
            final more = b.letters - a.letters;
            if (more != 0) return more;
            final higher = b.area.height.compareTo(a.area.height);
            return a.letters == 1 ? higher : -higher;
          });
    final kept = <Area>[];
    var length = 0.0;
    for (final (:area, letters: _) in found) {
      if (kept.length == _mostLines || length > _longest) break;
      if (kept.every((other) => other.sharedWith(area) < 0.4)) {
        kept.add(area);
        length += area.width / area.height;
      }
    }
    return kept..sort((a, b) => a.top.compareTo(b.top));
  }

  /// The pixels that are clearly darker, or brighter, than what is around them.
  Uint8List _ink({required bool isDark}) {
    final Raster(:light, :width, :height) = _picture;
    final sums = Sums(light, width, height);
    final ink = Uint8List(width * height);
    const reach = 14;
    for (var y = 0, i = 0; y < height; y++) {
      for (var x = 0; x < width; x++, i++) {
        final around = sums.mean(
          (x - reach).toDouble(),
          (y - reach).toDouble(),
          (x + reach + 1).toDouble(),
          (y + reach + 1).toDouble(),
        );
        final off = isDark ? around - light[i] : light[i] - around;
        if (off > 20) ink[i] = 1;
      }
    }
    return ink;
  }

  /// The connected shapes of [ink] that are as large as letters.
  List<Area> _letters(Uint8List ink) {
    final Raster(:width, :height) = _picture;
    final open = <int>[];
    final letters = <Area>[];
    for (var start = 0; start < ink.length; start++) {
      if (ink[start] != 1) continue;
      ink[start] = 2;
      open.add(start);
      var left = width;
      var right = 0;
      var top = height;
      var bottom = 0;
      while (open.isNotEmpty) {
        final i = open.removeLast();
        final x = i % width;
        final y = i ~/ width;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
        for (var ny = math.max(0, y - 1); ny <= y + 1 && ny < height; ny++) {
          for (var nx = math.max(0, x - 1); nx <= x + 1 && nx < width; nx++) {
            final next = ny * width + nx;
            if (ink[next] == 1) {
              ink[next] = 2;
              open.add(next);
            }
          }
        }
      }
      final high = bottom - top + 1;
      final wide = right - left + 1;
      // Small letters may touch each other.
      if (high >= _smallest && high <= _largest && wide <= high * 9) {
        if (letters.length == _mostLetters) return const [];
        letters.add(
          Area(
            left.toDouble(),
            top.toDouble(),
            wide.toDouble(),
            high.toDouble(),
          ),
        );
      }
    }
    return letters;
  }

  List<({Area area, int letters})> _linesOf(List<Area> unsorted) {
    final letters = [...unsorted]..sort((a, b) => a.left.compareTo(b.left));
    final lines = <List<Area>>[];
    for (final letter in letters) {
      List<Area>? best;
      var nearest = double.infinity;
      for (final line in lines) {
        final last = line.last;
        final high = math.max(last.height, letter.height);
        final gap = letter.left - last.right;
        final shared =
            math.min(last.bottom, letter.bottom) -
            math.max(last.top, letter.top);
        if (gap < high * 1.1 &&
            gap > -high * 0.5 &&
            shared > math.min(last.height, letter.height) * 0.6 &&
            high < math.min(last.height, letter.height) * 2.2 &&
            gap < nearest) {
          best = line;
          nearest = gap;
        }
      }
      if (best == null) {
        lines.add([letter]);
      } else {
        best.add(letter);
      }
    }
    return [
      for (final line in lines) (area: _around(line), letters: line.length),
    ];
  }

  /// The area of [line] with a little room around it.
  static Area _around(List<Area> line) {
    final left = line.map((a) => a.left).reduce(math.min);
    final top = line.map((a) => a.top).reduce(math.min);
    final right = line.map((a) => a.right).reduce(math.max);
    final bottom = line.map((a) => a.bottom).reduce(math.max);
    final room = (bottom - top) * 0.13;
    return Area(
      left - 2 * room,
      top - room,
      right - left + 4 * room,
      bottom - top + 2 * room,
    );
  }
}
