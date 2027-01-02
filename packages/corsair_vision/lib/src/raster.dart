import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// A part of a picture, in pixels that need not be whole.
@immutable
class const Area(
  final double left,
  final double top,
  final double width,
  final double height,
) {
  double get right => left + width;
  double get bottom => top + height;

  /// How much of the smaller one of both the two share, from 0 to 1.
  double sharedWith(Area other) =>
      _common(other) / math.min(width * height, other.width * other.height);

  /// How much of this one [other] covers, from 0 to 1. This one must not be
  /// empty.
  double coveredBy(Area other) => _common(other) / (width * height);

  double _common(Area other) {
    final across = math.min(right, other.right) - math.max(left, other.left);
    final down = math.min(bottom, other.bottom) - math.max(top, other.top);
    return across <= 0 || down <= 0 ? 0 : across * down;
  }

  /// This area in a picture that is [factor] times as large.
  Area scaled(double factor) =>
      Area(left * factor, top * factor, width * factor, height * factor);
}

/// A picture as brightness and two colors, each from 0 to 255.
class Raster {
  Raster._(this.width, this.height, this.light, this.blue, this.red);

  /// Reads [rgba], four bytes for each pixel. What is see-through is white.
  factory Raster.fromRgba(int width, int height, Uint8List rgba) {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      throw ArgumentError('There are no $width x $height pixels.');
    }
    final count = width * height;
    final light = Uint8List(count);
    final blue = Uint8List(count);
    final red = Uint8List(count);
    for (var i = 0, at = 0; i < count; i++, at += 4) {
      final alpha = rgba[at + 3];
      final white = 255 - alpha;
      final r = rgba[at] * alpha / 255 + white;
      final g = rgba[at + 1] * alpha / 255 + white;
      final b = rgba[at + 2] * alpha / 255 + white;
      final y = 0.299 * r + 0.587 * g + 0.114 * b;
      light[i] = y.round();
      blue[i] = (128 + 0.564 * (b - y)).round().clamp(0, 255);
      red[i] = (128 + 0.713 * (r - y)).round().clamp(0, 255);
    }
    return Raster._(width, height, light, blue, red);
  }

  final int width;
  final int height;

  /// The brightness, and how blue and how red each pixel is.
  final Uint8List light;
  final Uint8List blue;
  final Uint8List red;

  /// This picture without the thin straight lines of a table, whose parts look
  /// like letters. Only the brightness changes.
  Raster withoutRules() {
    final light = Uint8List.fromList(this.light);
    _dropRules(light, rows: height, length: width, along: 1, across: width);
    _dropRules(light, rows: width, length: height, along: width, across: 1);
    return Raster._(width, height, light, blue, red);
  }

  static void _dropRules(
    Uint8List light, {
    required int rows,
    required int length,
    required int along,
    required int across,
  }) {
    // No letter has a stroke that is this long.
    const shortest = 48;
    // A line is no thicker than twice this, and may cross others.
    const reach = 3;
    const longestGap = 4;
    final before = Uint8List.fromList(light);
    for (var row = reach; row < rows - reach; row++) {
      var start = -1;
      var last = -1;
      var side = 0;
      var filled = 0;
      for (var at = 0; at <= length; at++) {
        var now = 0;
        if (at < length) {
          final i = row * across + at * along;
          final up = before[i] - before[i - reach * across];
          final down = before[i] - before[i + reach * across];
          if (up > 12 && down > 12) now = 1;
          if (up < -12 && down < -12) now = -1;
        }
        if (now != 0 && now == side) {
          last = at;
          filled++;
        }
        final isOver = at == length || at - last > longestGap;
        if (start >= 0 && isOver) {
          // The strokes of many letters in a row have gaps.
          if (last - start >= shortest && filled > (last - start) * 0.85) {
            for (var x = start; x <= last; x++) {
              final i = row * across + x * along;
              light[i] =
                  (before[i - reach * across] + before[i + reach * across]) ~/
                  2;
            }
          }
          start = -1;
          side = 0;
        }
        if (now != 0 && start < 0) {
          start = last = at;
          filled = 1;
          side = now;
        }
      }
    }
  }

  /// The rows of this picture from [top] to before [bottom].
  Raster rows(int top, int bottom) {
    Uint8List part(Uint8List layer) =>
        Uint8List.sublistView(layer, top * width, bottom * width);
    return Raster._(width, bottom - top, part(light), part(blue), part(red));
  }

  /// This picture with no side longer than [longest].
  Raster within(int longest) {
    final side = math.max(width, height);
    if (side <= longest) return this;
    final scale = longest / side;
    final w = math.max(1, (width * scale).round());
    final h = math.max(1, (height * scale).round());
    return Raster._(
      w,
      h,
      _shrink(light, w, h),
      _shrink(blue, w, h),
      _shrink(red, w, h),
    );
  }

  /// This picture without its colors, [factor] times as large, for reading small
  /// text.
  Raster grayTimes(double factor) {
    final w = math.max(1, (width * factor).round());
    final h = math.max(1, (height * factor).round());
    final none = Uint8List(w * h)..fillRange(0, w * h, 128);
    final light = factor < 1
        ? _shrink(this.light, w, h)
        : factor == 1
        ? this.light
        : _enlarge(_enlarge(this.light, width, height, w), height, w, h);
    return Raster._(w, h, light, none, none);
  }

  /// [from] with [columns] pixels in each row instead of [width], and with its
  /// rows as columns, so that doing it twice enlarges both sides. Curves between
  /// the pixels keep the strokes of letters sharp.
  static Uint8List _enlarge(
    Uint8List from,
    int width,
    int height,
    int columns,
  ) {
    final to = Uint8List(columns * height);
    final scale = width / columns;
    for (var x = 0; x < columns; x++) {
      final at = (x + 0.5) * scale - 0.5;
      final left = at.floor();
      final t = at - left;
      final a = ((-0.5 * t + 1) * t - 0.5) * t;
      final b = (1.5 * t - 2.5) * t * t + 1;
      final c = ((-1.5 * t + 2) * t + 0.5) * t;
      final d = (0.5 * t - 0.5) * t * t;
      final i0 = (left - 1).clamp(0, width - 1);
      final i1 = left.clamp(0, width - 1);
      final i2 = (left + 1).clamp(0, width - 1);
      final i3 = (left + 2).clamp(0, width - 1);
      for (var y = 0, row = 0; y < height; y++, row += width) {
        final value =
            a * from[row + i0] +
            b * from[row + i1] +
            c * from[row + i2] +
            d * from[row + i3];
        to[x * height + y] = value < 0
            ? 0
            : value > 255
            ? 255
            : value.round();
      }
    }
    return to;
  }

  Uint8List _shrink(Uint8List from, int w, int h) {
    final sums = Sums(from, width, height);
    final to = Uint8List(w * h);
    final across = width / w;
    final down = height / h;
    for (var y = 0, i = 0; y < h; y++) {
      for (var x = 0; x < w; x++, i++) {
        to[i] = sums
            .mean(x * across, y * down, (x + 1) * across, (y + 1) * down)
            .round();
      }
    }
    return to;
  }
}

/// The sums of a layer of a picture, for quick means of any part of it.
class Sums {
  Sums(List<num> layer, this.width, this.height)
    : _sums = Float64List((width + 1) * (height + 1)) {
    final row = width + 1;
    for (var y = 0; y < height; y++) {
      var line = 0.0;
      for (var x = 0; x < width; x++) {
        line += layer[y * width + x];
        _sums[(y + 1) * row + x + 1] = _sums[y * row + x + 1] + line;
      }
    }
  }

  final int width;
  final int height;
  final Float64List _sums;

  /// The mean between these edges, which may lie within pixels. What is outside
  /// of the picture counts like its edge.
  double mean(double left, double top, double right, double bottom) {
    final l = left.clamp(0.0, width - 0.01);
    final t = top.clamp(0.0, height - 0.01);
    final r = right.clamp(l + 0.01, width.toDouble());
    final b = bottom.clamp(t + 0.01, height.toDouble());
    return (_at(r, b) - _at(l, b) - _at(r, t) + _at(l, t)) /
        ((r - l) * (b - t));
  }

  double _at(double x, double y) {
    final x0 = x >= width ? width - 1 : x.toInt();
    final y0 = y >= height ? height - 1 : y.toInt();
    final fx = x - x0;
    final fy = y - y0;
    final i = y0 * (width + 1) + x0;
    final j = i + width + 1;
    return (_sums[i] * (1 - fx) + _sums[i + 1] * fx) * (1 - fy) +
        (_sums[j] * (1 - fx) + _sums[j + 1] * fx) * fy;
  }
}
