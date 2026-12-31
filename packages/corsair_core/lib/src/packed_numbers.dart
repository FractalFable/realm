import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// The numbers of a network for a device that only plays: those of single cards
/// and moves in 8 bits each instead of 32, and none for a row that is all zero.
/// A bot plays as well with them, but it cannot learn.
///
/// The rows differ a lot in size, so each has a step of its own.
class PackedNumbers {
  PackedNumbers._(
    this._parts,
    this._widths,
    this._steps,
    this._plain,
    this._rowSteps,
    this._rows,
  ) : _starts = Uint32List(_rowSteps.length) {
    var row = 0;
    var start = 0;
    for (final (i, (from, to)) in _parts.indexed) {
      _firstRow.add(row);
      final width = _widths[i];
      if (width == null) continue;
      for (final end = row + (to - from) ~/ width; row < end; row++) {
        _starts[row] = start;
        if (_rowSteps[row] > 0) start += width;
      }
    }
    if (start != _rows.length) {
      throw const FormatException('The rows do not fit.');
    }
  }

  /// Packs [values]. [parts] are where its parts begin and end, and [widths] how
  /// long a row of each is, or `null` for a part that keeps 16 bits.
  /// A row for which [isUnused] says so becomes zero.
  factory PackedNumbers.of(
    Float32List values, {
    required List<(int, int)> parts,
    required List<int?> widths,
    bool Function(int part, int from, int to)? isUnused,
  }) {
    double mostOf(int from, int to) {
      var most = .0;
      for (var i = from; i < to; i++) {
        final size = values[i].abs();
        if (!size.isFinite) {
          throw StateError('Number $i of the network is ${values[i]}.');
        }
        if (size > most) most = size;
      }
      return most;
    }

    final steps = <double>[];
    final plain = <int>[];
    final rowSteps = <int>[];
    final rows = BytesBuilder(copy: false);
    for (final (i, (from, to)) in parts.indexed) {
      final most = math.max(1e-9, mostOf(from, to));
      final width = widths[i];
      if (width == null) {
        steps.add(most / 32767);
        for (var j = from; j < to; j++) {
          plain.add((values[j] / steps.last).round());
        }
        continue;
      }
      steps.add(most / _most);
      for (var at = from; at < to; at += width) {
        final size = mostOf(at, at + width) / _most;
        // The next bigger step, so that the biggest number still fits.
        final step = size == 0
            ? 0
            : 255 + (_finer * math.log(size / steps.last) / math.ln2).ceil();
        if (step < 1 || (isUnused?.call(i, at, at + width) ?? false)) {
          rowSteps.add(0);
          continue;
        }
        rowSteps.add(math.min(step, 255));
        final one = steps.last * _shareOf(rowSteps.last);
        rows.add(
          Int8List.fromList([
            for (var j = at; j < at + width; j++)
              (values[j] / one).round().clamp(-_most, _most),
          ]).buffer.asUint8List(),
        );
      }
    }
    return PackedNumbers._(
      parts,
      widths,
      steps,
      Int16List.fromList(plain),
      Uint8List.fromList(rowSteps),
      Int8List.sublistView(rows.takeBytes()),
    );
  }

  /// Reads what [pieces] wrote, with the numbers that belong to it. Throws a
  /// [FormatException] if they do not fit.
  factory PackedNumbers.read({
    required List<(int, int)> parts,
    required List<int?> widths,
    required List<double> steps,
    required String plain,
    required String rowSteps,
    required String rows,
  }) {
    final bytes = ByteData.sublistView(base64Decode(plain));
    final numbers = Int16List(bytes.lengthInBytes ~/ 2);
    for (var i = 0; i < numbers.length; i++) {
      numbers[i] = bytes.getInt16(2 * i, Endian.little);
    }
    final sizes = base64Decode(rowSteps);
    var plainCount = 0;
    var rowCount = 0;
    for (final (i, (from, to)) in parts.indexed) {
      if (widths[i] case final width?) {
        rowCount += (to - from) ~/ width;
      } else {
        plainCount += to - from;
      }
    }
    if (steps.length != parts.length ||
        bytes.lengthInBytes != 2 * plainCount ||
        sizes.length != rowCount) {
      throw const FormatException('The numbers do not fit.');
    }
    return PackedNumbers._(
      parts,
      widths,
      steps,
      numbers,
      sizes,
      Int8List.sublistView(base64Decode(rows)),
    );
  }

  /// The biggest number in 8 bits.
  static const _most = 127;

  /// How many steps of rows there are until one is twice as big.
  static const _finer = 8;

  static double _shareOf(int step) =>
      math.pow(2, (step - 255) / _finer).toDouble();

  final List<(int, int)> _parts;
  final List<int?> _widths;

  /// What one is worth in each part, for rows in the one with the biggest
  /// number.
  final List<double> _steps;

  /// The parts without rows, one after the other.
  final Int16List _plain;

  /// How the step of each row compares with that of its part, or 0 for a row
  /// that is all zero and not in [_rows].
  final Uint8List _rowSteps;
  final Int8List _rows;

  /// Where each row begins in [_rows].
  final Uint32List _starts;
  final List<int> _firstRow = [];

  int get length => _parts.last.$2;

  /// Adds [count] numbers from [from] on to those in [to] from [at] on. They
  /// have to be whole rows of one part, or lie in parts without rows.
  void addTo(Float32List to, int from, int at, int count) {
    var plain = 0;
    for (final (i, (start, end)) in _parts.indexed) {
      final width = _widths[i];
      final first = math.max(from, start);
      final last = math.min(from + count, end);
      if (width == null) {
        final step = _steps[i];
        for (var j = first; j < last; j++) {
          to[at + j - from] += _plain[plain + j - start] * step;
        }
        plain += end - start;
      } else if (first < last) {
        assert(
          (first - start) % width == 0 && (last - start) % width == 0,
          'Only whole rows can be added.',
        );
        var row = _firstRow[i] + (first - start) ~/ width;
        for (var j = first; j < last; j += width, row++) {
          if (_rowSteps[row] == 0) continue;
          final step = _steps[i] * _shareOf(_rowSteps[row]);
          final here = at + j - from;
          final there = _starts[row];
          for (var k = 0; k < width; k++) {
            to[here + k] += _rows[there + k] * step;
          }
        }
      }
    }
  }

  /// All numbers, for whoever needs more than some of them.
  Float32List whole() {
    final all = Float32List(length);
    addTo(all, 0, 0, length);
    return all;
  }

  /// What [PackedNumbers.read] needs, as fields of JSON in pieces of text.
  Iterable<String> get pieces sync* {
    yield '"sizes":${jsonEncode(_steps)}';
    final plain = ByteData(2 * _plain.length);
    for (final (i, number) in _plain.indexed) {
      plain.setInt16(2 * i, number, Endian.little);
    }
    yield ',"values":"${base64Encode(plain.buffer.asUint8List())}"';
    yield ',"rowSizes":"${base64Encode(_rowSteps)}","rows":"';
    // Only whole groups of 3 bytes can be joined as Base64.
    const most = 60000;
    for (var from = 0; from < _rows.length; from += most) {
      yield base64Encode(
        Uint8List.sublistView(_rows, from, math.min(from + most, _rows.length)),
      );
    }
    yield '"';
  }
}
