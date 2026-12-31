import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Numbers in rows and columns, with [depth] of them at each place.
class Sheet(
  final int rows,
  final int columns,
  final int depth, [
  Float32List? values,
]) {
  final Float32List values = values ?? Float32List(rows * columns * depth);
}

/// One layer of a small neural network that `tool/teach` has taught.
class Layer._(
  final int _rows,
  final int _columns,
  final int _from,
  final int _to,
  final Float64List _weights,
  final Float64List _bias,
) {
  /// What each place of [input] and its neighbors say together. Without
  /// [isPadded], places at the edge that lack neighbors are left out.
  Sheet on(Sheet input, {bool isPadded = true, bool isLast = false}) {
    final up = isPadded ? _rows ~/ 2 : 0;
    final left = isPadded ? _columns ~/ 2 : 0;
    final rows = isPadded ? input.rows : input.rows - _rows + 1;
    final columns = isPadded ? input.columns : input.columns - _columns + 1;
    final output = Sheet(math.max(0, rows), math.max(0, columns), _to);
    final Sheet(values: from) = input;
    final Sheet(values: to) = output;
    final weights = _weights;
    final width = _to;
    // Browsers are much slower with numbers of 32 bits.
    final sums = Float64List(width);
    for (var y = 0, o = 0; y < output.rows; y++) {
      for (var x = 0; x < output.columns; x++, o += width) {
        sums.setAll(0, _bias);
        for (var dy = 0; dy < _rows; dy++) {
          final iy = y + dy - up;
          if (iy < 0 || iy >= input.rows) continue;
          for (var dx = 0; dx < _columns; dx++) {
            final ix = x + dx - left;
            if (ix < 0 || ix >= input.columns) continue;
            var at = (iy * input.columns + ix) * _from;
            var w = (dy * _columns + dx) * _from * width;
            for (var c = 0; c < _from; c++, at++, w += width) {
              final value = from[at];
              // About half of all numbers are zero.
              if (value == 0) continue;
              for (var i = 0; i < width; i++) {
                sums[i] += value * weights[w + i];
              }
            }
          }
        }
        for (var i = 0; i < width; i++) {
          final sum = sums[i];
          to[o + i] = isLast || sum > 0 ? sum : 0;
        }
      }
    }
    return output;
  }
}

/// The largest number of each [rows] x [columns] places.
Sheet largestOf(Sheet input, int rows, int columns) {
  final depth = input.depth;
  final output = Sheet(input.rows ~/ rows, input.columns ~/ columns, depth);
  for (var y = 0, o = 0; y < output.rows; y++) {
    for (var x = 0; x < output.columns; x++) {
      for (var c = 0; c < depth; c++, o++) {
        var most = double.negativeInfinity;
        for (var dy = 0; dy < rows; dy++) {
          for (var dx = 0; dx < columns; dx++) {
            final value =
                input.values[((y * rows + dy) * input.columns +
                            x * columns +
                            dx) *
                        depth +
                    c];
            if (value > most) most = value;
          }
        }
        output.values[o] = most;
      }
    }
  }
  return output;
}

/// Reads the layers that `tool/teach` wrote as [text], each with the size in
/// [shapes]: rows, columns, and how many numbers go in and out.
List<Layer> readLayers(String text, List<(int, int, int, int)> shapes) {
  final data = ByteData.sublistView(base64Decode(text));
  var at = 0;
  double next() => data.getFloat32((at += 4) - 4, Endian.little);
  final layers = <Layer>[];
  for (final (rows, columns, from, to) in shapes) {
    final bias = Float64List(to);
    final scale = Float32List(to);
    for (var i = 0; i < to; i++) {
      bias[i] = next();
    }
    for (var i = 0; i < to; i++) {
      scale[i] = next();
    }
    final weights = Float64List(rows * columns * from * to);
    for (var i = 0; i < weights.length; i++) {
      weights[i] = data.getInt8(at++) * scale[i % to];
    }
    layers.add(Layer._(rows, columns, from, to, weights, bias));
  }
  if (at != data.lengthInBytes) {
    throw const FormatException('The layers have another size.');
  }
  return layers;
}
