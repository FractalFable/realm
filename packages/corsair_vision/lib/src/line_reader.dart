import 'dart:math' as math;
import 'dart:typed_data';

import 'layers.dart';
import 'line_layers.dart';
import 'raster.dart';

/// Text in a picture. There are only capital letters, because small ones never
/// make a difference here.
typedef TextLine = ({String text, double certainty, Area area});

/// Reads one line of printed text.
class LineReader(Raster picture) {
  final Sums _light = Sums(picture.light, picture.width, picture.height);

  static const _letters =
      "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-.×'&!/:#,()[]+\" ";
  static const _height = 24;

  static final List<Layer> _layers = readLayers(lineLayers, const [
    (3, 3, 1, 16),
    (3, 3, 16, 32),
    (3, 3, 32, 48),
    (1, 1, 144, 64),
    (1, 5, 64, 96),
    (1, 5, 96, 96),
    (1, 1, 96, _letters.length + 1),
  ]);

  /// What stands in [area], which is as high as the letters.
  TextLine read(Area area) {
    final columns = math.max(8, (area.width * _height / area.height).round());
    var sheet = _sheetOf(area, columns);
    for (final (i, layer) in _layers.take(3).indexed) {
      sheet = largestOf(layer.on(sheet), 2, i == 0 ? 2 : 1);
    }
    sheet = _layers[3].on(_flat(sheet));
    sheet = _layers[4].on(sheet);
    final more = _layers[5].on(sheet);
    for (var i = 0; i < sheet.values.length; i++) {
      sheet.values[i] += more.values[i];
    }
    return _spell(_layers[6].on(sheet, isLast: true), area);
  }

  Sheet _sheetOf(Area area, int columns) {
    final sheet = Sheet(_height, columns, 1);
    final Sheet(:values) = sheet;
    var sum = 0.0;
    var squares = 0.0;
    for (var y = 0, i = 0; y < _height; y++) {
      for (var x = 0; x < columns; x++, i++) {
        final value = _light.mean(
          area.left + area.width * x / columns,
          area.top + area.height * y / _height,
          area.left + area.width * (x + 1) / columns,
          area.top + area.height * (y + 1) / _height,
        );
        values[i] = value;
        sum += value;
        squares += value * value;
      }
    }
    final mean = sum / values.length;
    final spread =
        math.sqrt(math.max(0, squares / values.length - mean * mean)) + 4;
    for (var i = 0; i < values.length; i++) {
      values[i] = (values[i] - mean) / spread;
    }
    return sheet;
  }

  /// One row, with everything that stands above each other in one place.
  static Sheet _flat(Sheet sheet) {
    final Sheet(:rows, :columns, :depth, :values) = sheet;
    final flat = Sheet(1, columns, rows * depth);
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < columns; x++) {
        for (var c = 0; c < depth; c++) {
          flat.values[(x * rows + y) * depth + c] =
              values[(y * columns + x) * depth + c];
        }
      }
    }
    return flat;
  }

  static TextLine _spell(Sheet sheet, Area area) {
    final text = StringBuffer();
    var last = 0;
    var certainty = 0.0;
    var letters = 0;
    for (var x = 0; x < sheet.columns; x++) {
      final scores = Float32List.sublistView(
        sheet.values,
        x * sheet.depth,
        (x + 1) * sheet.depth,
      );
      var best = 0;
      for (var i = 1; i < scores.length; i++) {
        if (scores[i] > scores[best]) best = i;
      }
      if (best != 0 && best != last) {
        text.write(_letters[best - 1]);
        var all = 0.0;
        for (final score in scores) {
          all += math.exp(score - scores[best]);
        }
        certainty += 1 / all;
        letters++;
      }
      last = best;
    }
    return (
      text: text.toString().trim(),
      certainty: letters == 0 ? 0 : certainty / letters,
      area: area,
    );
  }
}
