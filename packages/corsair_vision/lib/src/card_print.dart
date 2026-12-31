import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'raster.dart';

/// The width of a card for each unit of its height.
const double cardShape = 480 / 670;

const _columns = 12;
const _rows = 16;
const _colorColumns = 6;
const _colorRows = 8;
const _lightCells = _columns * _rows;
const _colorCells = _colorColumns * _colorRows;

/// How many bytes describe one picture.
const int printLength = _lightCells + 2 * _colorCells;

/// The edge of a card differs from one scan to the next.
const _edge = 0.035;

/// One different cell, such as below the number of copies, counts no more than
/// this.
const _mostLight = 40;
const _mostColor = 36;

/// Describes parts of one picture so that they can be compared.
class Printer(Raster picture) {
  final Sums _light = Sums(picture.light, picture.width, picture.height);
  final Sums _blue = Sums(picture.blue, picture.width, picture.height);
  final Sums _red = Sums(picture.red, picture.width, picture.height);

  /// How the card in [area] looks: 12 x 16 cells of brightness against the mean
  /// of the card, and 6 x 8 of each color.
  Int8List of(Area area) {
    final left = area.left + area.width * _edge;
    final top = area.top + area.height * _edge;
    final width = area.width * (1 - 2 * _edge);
    final height = area.height * (1 - 2 * _edge);
    final light = Float64List(_lightCells);
    var sum = 0.0;
    var squares = 0.0;
    for (var row = 0, i = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++, i++) {
        final value = _light.mean(
          left + width * column / _columns,
          top + height * row / _rows,
          left + width * (column + 1) / _columns,
          top + height * (row + 1) / _rows,
        );
        light[i] = value;
        sum += value;
        squares += value * value;
      }
    }
    final mean = sum / _lightCells;
    final spread =
        math.sqrt(math.max(0, squares / _lightCells - mean * mean)) + 4;
    final print = Int8List(printLength);
    for (var i = 0; i < _lightCells; i++) {
      print[i] = ((light[i] - mean) / spread * 32).round().clamp(-100, 100);
    }
    for (final (index, sums) in [_blue, _red].indexed) {
      for (var row = 0, i = 0; row < _colorRows; row++) {
        for (var column = 0; column < _colorColumns; column++, i++) {
          final value = sums.mean(
            left + width * column / _colorColumns,
            top + height * row / _colorRows,
            left + width * (column + 1) / _colorColumns,
            top + height * (row + 1) / _colorRows,
          );
          print[_lightCells + index * _colorCells + i] = (value - 128)
              .round()
              .clamp(-100, 100);
        }
      }
    }
    return print;
  }
}

/// A card that looks like a part of a picture, and how different it is: about
/// 0.1 for the same picture, and more than 0.4 for most others.
typedef PrintMatch = ({String cardId, double distance});

/// How the pictures of all cards look.
class CardPrints {
  /// Puts [prints] into one list. Several may be of the same card.
  factory CardPrints(Iterable<(String cardId, Int8List print)> prints) {
    final all = [...prints];
    final bytes = Int8List(all.length * printLength);
    for (final (i, (_, print)) in all.indexed) {
      bytes.setAll(i * printLength, print);
    }
    return CardPrints._([for (final (id, _) in all) id], bytes);
  }

  CardPrints._(this.cardIds, this._bytes)
    : _rough = Int8List(cardIds.length * _roughLength) {
    for (var i = 0; i < cardIds.length; i++) {
      _rough.setAll(i * _roughLength, _roughly(_bytes, i * printLength));
    }
  }

  /// Reads what [toBytes] wrote, or throws a [FormatException].
  factory CardPrints.fromBytes(Uint8List bytes) {
    final ids = _idsIn(bytes);
    if (ids == null) throw const FormatException('These are no card prints.');
    return CardPrints._(
      ids,
      Int8List.fromList(
        Int8List.sublistView(bytes, bytes.length - ids.length * printLength),
      ),
    );
  }

  /// Whether [CardPrints.fromBytes] can read [bytes]. This is quick.
  static bool canRead(Uint8List bytes) => _idsIn(bytes) != null;

  static List<String>? _idsIn(Uint8List bytes) {
    final head = bytes.indexOf(10);
    if (head < 0) return null;
    return switch (utf8
        .decode(bytes.sublist(0, head), allowMalformed: true)
        .split(' ')) {
      [_format, ...final ids]
          when bytes.length == head + 1 + ids.length * printLength =>
        ids,
      _ => null,
    };
  }

  /// Changes whenever [Printer] sees something else.
  static const _format = 'card-prints-1';

  /// The card of each print.
  final List<String> cardIds;
  final Int8List _bytes;

  /// The same with much larger cells, which is enough to leave out most cards.
  final Int8List _rough;
  static const _roughLength = 40;
  static const _roughCount = 80;

  static Int8List _roughly(Int8List print, int from) {
    final rough = Int8List(_roughLength);
    var to = 0;
    void add(int start, int columns, int rows, int across, int down) {
      for (var row = 0; row < rows; row += down) {
        for (var column = 0; column < columns; column += across) {
          var sum = 0;
          for (var y = row; y < row + down; y++) {
            for (var x = column; x < column + across; x++) {
              sum += print[from + start + y * columns + x];
            }
          }
          rough[to++] = (sum / (across * down)).round();
        }
      }
    }

    add(0, _columns, _rows, 3, 4);
    add(_lightCells, _colorColumns, _colorRows, 2, 2);
    add(_lightCells + _colorCells, _colorColumns, _colorRows, 2, 2);
    return rough;
  }

  /// The prints that are roughly like [print].
  List<int> _roughlyLike(Int8List print) {
    final rough = _roughly(print, 0);
    final sums = Int32List(cardIds.length);
    final counts = Int32List(_roughLength * 200);
    for (var index = 0, at = 0; index < cardIds.length; index++) {
      var sum = 0;
      for (var i = 0; i < _roughLength; i++, at++) {
        final off = (rough[i] - _rough[at]).abs();
        sum += off > 60 ? 60 : off;
      }
      sums[index] = sum;
      counts[sum]++;
    }
    var most = 0;
    for (var those = 0; those < _roughCount && most < counts.length; most++) {
      those += counts[most];
    }
    return [
      for (var index = 0; index < cardIds.length; index++)
        if (sums[index] < most) index,
    ];
  }

  /// A line with the format and the card IDs, and then [printLength] bytes for
  /// each of them.
  Uint8List toBytes() =>
      (BytesBuilder(copy: false)
            ..add(utf8.encode('${[_format, ...cardIds].join(' ')}\n'))
            ..add(Uint8List.sublistView(_bytes)))
          .toBytes();

  /// How different [print] is from the one at [index].
  double distance(Int8List print, int index) =>
      _sum(print, index * printLength, 1 << 30) / _scale;

  static const _scale = _lightCells * 32.0;

  int _sum(Int8List print, int from, int most) {
    var sum = 0;
    for (var i = 0; i < _lightCells; i++) {
      final off = (print[i] - _bytes[from + i]).abs();
      sum += off > _mostLight ? _mostLight : off;
      // Most cards look so different that a few rows are enough.
      if (i % 24 == 23 && sum >= most) return sum;
    }
    for (var i = _lightCells; i < printLength; i++) {
      final off = (print[i] - _bytes[from + i]).abs();
      sum += (off > _mostColor ? _mostColor : off) * 2;
    }
    return sum;
  }

  /// The [count] prints that are most like [print], the best one first.
  List<({int index, double distance})> closest(
    Int8List print, {
    int count = 5,
  }) {
    final best = <({int index, int sum})>[];
    for (final index in _roughlyLike(print)) {
      final most = best.length < count ? 1 << 30 : best.last.sum;
      final sum = _sum(print, index * printLength, most);
      if (sum >= most) continue;
      var place = best.length;
      while (place > 0 && best[place - 1].sum > sum) {
        place--;
      }
      best.insert(place, (index: index, sum: sum));
      if (best.length > count) best.removeLast();
    }
    return [
      for (final (:index, :sum) in best) (index: index, distance: sum / _scale),
    ];
  }
}
