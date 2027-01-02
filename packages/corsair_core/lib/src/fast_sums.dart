import 'dart:typed_data';

import 'bot_network.dart';

/// Works out a [BotNetwork] whose numbers stay as they are, four numbers at a
/// time.
///
/// A browser does it in another way, with the same results.
class FastSums {
  FastSums._(this._network) {
    final NetworkLayout(:first, :second, :valueAt, :mixAt, :topAt, :length) =
        _network.layout;
    _numbers = _foursOf(0, valueAt);
    _mixes = _foursOf(mixAt, topAt);
    _top = _foursOf(topAt, length);
    _first = Float32x4List(first ~/ 4);
    _second = Float32x4List(second ~/ 4);
    _mixed = Float32x4List(second ~/ 4);
  }

  /// The sums of [network], or `null` if its layers don't fit.
  static FastSums? of(BotNetwork network) {
    final NetworkLayout(:first, :second) = network.layout;
    return first % 8 == 0 && second % 8 == 0 ? FastSums._(network) : null;
  }

  Float32x4List _foursOf(int from, int to) =>
      _network.values.sublist(from, to).buffer.asFloat32x4List();

  final BotNetwork _network;

  /// The rows of the cards, the dense numbers, and the first sums, and what is
  /// added to each second sum anyway.
  late final Float32x4List _numbers;

  /// What each feature of a move adds to each second sum, and what those of a
  /// move count.
  late final Float32x4List _mixes;
  late final Float32x4List _top;

  late final Float32x4List _first;
  late final Float32x4List _second;
  late final Float32x4List _mixed;

  /// The next rows to add up, and how much each of them counts.
  final Int32List _places = Int32List(64);
  final Float32List _amounts = Float32List(64);
  int _count = 0;

  /// Adds the row of [numbers] at [place] to the sums [to]. [_add] does the last
  /// ones.
  void _take(
    int place,
    double amount,
    Float32x4List numbers,
    Float32x4List to,
  ) {
    if (_count == _places.length) {
      _add(numbers, to);
    }
    _places[_count] = place >> 2;
    _amounts[_count++] = amount;
  }

  void _add(Float32x4List numbers, Float32x4List to) {
    final length = to.length;
    final places = _places;
    final amounts = _amounts;
    var r = 0;
    for (; r + 4 <= _count; r += 4) {
      final a = places[r];
      final b = places[r + 1];
      final c = places[r + 2];
      final d = places[r + 3];
      final x = Float32x4.splat(amounts[r]);
      final y = Float32x4.splat(amounts[r + 1]);
      final z = Float32x4.splat(amounts[r + 2]);
      final w = Float32x4.splat(amounts[r + 3]);
      for (var i = 0; i < length; i++) {
        to[i] =
            to[i] +
            x * numbers[a + i] +
            y * numbers[b + i] +
            (z * numbers[c + i] + w * numbers[d + i]);
      }
    }
    for (; r < _count; r++) {
      final a = places[r];
      final x = Float32x4.splat(amounts[r]);
      for (var i = 0; i < length; i++) {
        to[i] += x * numbers[a + i];
      }
    }
    _count = 0;
  }

  /// See [NetworkRun.readState].
  void readState(NetworkInput input, Float64List first, Float64List second) {
    final layout = _network.layout;
    _first.fillRange(0, _first.length, Float32x4.zero());
    for (var r = 0; r < input.rowCount; r++) {
      _take(input.rows[r], 1, _numbers, _first);
    }
    final dense = input.dense;
    for (var i = 0; i < dense.length; i++) {
      if (dense[i] != 0) {
        _take(layout.denseAt + i * layout.first, dense[i], _numbers, _first);
      }
    }
    _add(_numbers, _first);
    _second.setRange(
      0,
      _second.length,
      _numbers,
      (layout.hiddenAt + layout.first * layout.second) >> 2,
    );
    final sums = _first.buffer.asFloat32List();
    for (var i = 0; i < sums.length; i++) {
      final sum = first[i] = sums[i];
      if (sum > 0) {
        _take(layout.hiddenAt + i * layout.second, sum, _numbers, _second);
      }
    }
    _add(_numbers, _second);
    final none = Float32x4.zero();
    for (var i = 0; i < _second.length; i++) {
      _second[i] = _second[i].max(none);
    }
    second.setAll(0, _second.buffer.asFloat32List());
  }

  /// See [NetworkRun.scoresOf]. It is about the last [readState].
  Float64List scoresOf(NetworkInput input) {
    final NetworkLayout(:second, :moveAt) = _network.layout;
    final values = _network.values;
    final sums = _second.buffer.asFloat32List();
    final result = Float64List(input.moveCount);
    final NetworkInput(
      moveStarts: starts,
      moveFeatures: features,
      moveAmounts: amounts,
    ) = input;
    _round++;
    final none = Float32x4.zero();
    for (var m = 0; m < result.length; m++) {
      var score = 0.0;
      _mixed.setAll(0, _second);
      for (var f = starts[m]; f < starts[m + 1]; f++) {
        final feature = features[f];
        if (_roundOf[feature] != _round) {
          // Most moves have features in common.
          _roundOf[feature] = _round;
          final row = moveAt + feature * (second + 1);
          var part = values[row + second];
          for (var j = 0; j < second; j++) {
            part += sums[j] * values[row + j];
          }
          _partOf[feature] = part;
        }
        score += _partOf[feature] * amounts[f];
        _take(feature * second, amounts[f], _mixes, _mixed);
      }
      _add(_mixes, _mixed);
      var total = none;
      for (var i = 0; i < _mixed.length; i++) {
        total += _mixed[i].max(none) * _top[i];
      }
      result[m] = score + total.x + total.y + total.z + total.w;
    }
    return result;
  }

  late final Float64List _partOf = Float64List(_network.layout.moves);
  late final Int32List _roundOf = Int32List(_network.layout.moves);
  int _round = 0;
}
