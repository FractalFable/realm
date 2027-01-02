import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'bot_network.dart';

@JS('WebAssembly.Module')
extension type _Module._(JSObject _) implements JSObject {
  external _Module(JSUint8Array bytes);
}

@JS('WebAssembly.Instance')
extension type _Instance._(JSObject _) implements JSObject {
  external _Instance(_Module module);
  external _Exports get exports;
}

extension type _Exports._(JSObject _) implements JSObject {
  external _Memory get memory;
  external void add(int places, int amounts, int count, int to, int bytes);
  external double match(int a, int b, int bytes);
}

extension type _Memory._(JSObject _) implements JSObject {
  external void grow(int pages);
  external JSArrayBuffer get buffer;
}

/// Works out a [BotNetwork] whose numbers stay as they are, four numbers at a
/// time.
///
/// JavaScript can only add one by one, and turns each number into a longer one
/// before. That takes about 20 times as long. WebAssembly has no such way
/// around: it has a memory of its own, so the numbers are copied there once.
class FastSums {
  FastSums._(this._network, this._sums) {
    final NetworkLayout(:first, :second, :length) = _network.layout;
    _first = length;
    _second = _first + first;
    _mixed = _second + second;
    _places = _mixed + second;
    _amounts = _places + _most;
    _sums.memory.grow(((_amounts + _most) * 4 / 65536).ceil());
    final buffer = _sums.memory.buffer.toDart;
    _numbers = buffer.asFloat32List()..setAll(0, _network.values);
    _whole = buffer.asInt32List();
  }

  /// The sums of [network], whose numbers stay as they are, or `null` if this is
  /// no browser that can do it.
  static FastSums? of(BotNetwork network) {
    final NetworkLayout(:first, :second) = network.layout;
    // It adds eight numbers in each step.
    if (first % 8 != 0 || second % 8 != 0) {
      return null;
    }
    try {
      return FastSums._(network, _Instance(_module).exports);
      // The browser throws its own objects, which are no Exception.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return null;
    }
  }

  static final _module = _Module(base64Decode(_code).toJS);

  /// `tool/fast_sums.wat`.
  static const _code =
      'AGFzbQEAAAABEAJgBX9/f39/AGADf39/AX0DAwIAAQUDAQABBxgDBm1lbW9yeQIAA2FkZAAA'
      'BW1hdGNoAAEK7QMCjAMCBX8EewJAA0AgAkEESQ0BIAAoAgAhBiAAKAIEIQcgACgCCCEIIAAo'
      'AgwhCSAB/QkCACEKIAH9CQIEIQsgAf0JAgghDCAB/QkCDCENQQAhBQNAIAMgBWogAyAFav0A'
      'BAAgCiAGIAVq/QAEAP3mAf3kASALIAcgBWr9AAQA/eYB/eQBIAwgCCAFav0ABAD95gEgDSAJ'
      'IAVq/QAEAP3mAf3kAf3kAf0LBAAgAyAFaiADIAVq/QAEECAKIAYgBWr9AAQQ/eYB/eQBIAsg'
      'ByAFav0ABBD95gH95AEgDCAIIAVq/QAEEP3mASANIAkgBWr9AAQQ/eYB/eQB/eQB/QsEECAF'
      'QSBqIgUgBEkNAAsgAEEQaiEAIAFBEGohASACQQRrIQIMAAsLAkADQCACRQ0BIAAoAgAhBiAB'
      '/QkCACEKQQAhBQNAIAMgBWogAyAFav0ABAAgCiAGIAVq/QAEAP3mAf3kAf0LBAAgBUEQaiIF'
      'IARJDQALIABBBGohACABQQRqIQEgAkEBayECDAALCwtdAgF/AXsDQCAE/QwAAAAAAAAAAAAA'
      'AAAAAAAAIAAgA2r9AAQA/esBIAEgA2r9AAQA/eYB/eQBIQQgA0EQaiIDIAJJDQALIAT9HwAg'
      'BP0fAZIgBP0fAiAE/R8DkpIL';

  final BotNetwork _network;
  final _Exports _sums;
  late final Float32List _numbers;
  late final Int32List _whole;

  /// Where the sums of both layers are, and those for a move.
  late final int _first;
  late final int _second;
  late final int _mixed;

  /// The next rows to add up, and how much each of them counts.
  late final int _places;
  late final int _amounts;
  static const _most = 64;
  int _count = 0;

  /// Adds the row of numbers at [place] to the [length] sums at [to]. [_add]
  /// does the last ones.
  void _take(int place, double amount, int to, int length) {
    if (_count == _most) {
      _add(to, length);
    }
    _whole[_places + _count] = 4 * place;
    _numbers[_amounts + _count++] = amount;
  }

  void _add(int to, int length) {
    _sums.add(4 * _places, 4 * _amounts, _count, 4 * to, 4 * length);
    _count = 0;
  }

  /// See [NetworkRun.readState].
  void readState(NetworkInput input, Float64List first, Float64List second) {
    final layout = _network.layout;
    final numbers = _numbers..fillRange(_first, _first + layout.first, 0);
    for (var r = 0; r < input.rowCount; r++) {
      _take(input.rows[r], 1, _first, layout.first);
    }
    final dense = input.dense;
    for (var i = 0; i < dense.length; i++) {
      if (dense[i] != 0) {
        _take(
          layout.denseAt + i * layout.first,
          dense[i],
          _first,
          layout.first,
        );
      }
    }
    _add(_first, layout.first);
    final added = layout.hiddenAt + layout.first * layout.second;
    numbers.setRange(_second, _second + layout.second, numbers, added);
    for (var i = 0; i < layout.first; i++) {
      final sum = first[i] = numbers[_first + i];
      if (sum > 0) {
        _take(layout.hiddenAt + i * layout.second, sum, _second, layout.second);
      }
    }
    _add(_second, layout.second);
    for (var j = 0; j < layout.second; j++) {
      final sum = math.max<double>(0, numbers[_second + j]);
      second[j] = numbers[_second + j] = sum;
    }
  }

  /// See [NetworkRun.scoresOf]. It is about the last [readState].
  Float64List scoresOf(NetworkInput input) {
    final NetworkLayout(:second, :moveAt, :mixAt, :topAt) = _network.layout;
    final numbers = _numbers;
    final result = Float64List(input.moveCount);
    final NetworkInput(
      moveStarts: starts,
      moveFeatures: features,
      moveAmounts: amounts,
    ) = input;
    _round++;
    for (var m = 0; m < result.length; m++) {
      var score = 0.0;
      numbers.setRange(_mixed, _mixed + second, numbers, _second);
      for (var f = starts[m]; f < starts[m + 1]; f++) {
        final feature = features[f];
        if (_roundOf[feature] != _round) {
          // Most moves have features in common.
          _roundOf[feature] = _round;
          final row = moveAt + feature * (second + 1);
          _partOf[feature] =
              numbers[row + second] +
              _sums.match(4 * _second, 4 * row, 4 * second);
        }
        score += _partOf[feature] * amounts[f];
        _take(mixAt + feature * second, amounts[f], _mixed, second);
      }
      _add(_mixed, second);
      result[m] = score + _sums.match(4 * _mixed, 4 * topAt, 4 * second);
    }
    return result;
  }

  late final Float64List _partOf = Float64List(_network.layout.moves);
  late final Int32List _roundOf = Int32List(_network.layout.moves);
  int _round = 0;
}
