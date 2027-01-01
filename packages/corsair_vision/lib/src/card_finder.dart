import 'dart:math' as math;
import 'dart:typed_data';

import 'card_print.dart';
import 'raster.dart';

/// Something in the shape of a card, and which cards it looks like, the most
/// likely one first.
typedef FoundCard = ({Area area, List<PrintMatch> looksLike});

/// Finds cards that lie straight in a picture, such as the grid of a deck.
class CardFinder(final CardPrints _prints) {
  /// Cards of [_narrowest] to [_widest] pixels are looked for in pictures of
  /// these sizes, so that large ones take no longer than small ones.
  static const _sides = [1000, 480, 230];
  static const _narrowest = 44.0;
  static const _widest = 96.0;

  /// The cards in [picture], row by row. Those that look like no known card are
  /// among them if they are in line with others.
  List<FoundCard> find(Raster picture) {
    final longest = math.max(picture.width, picture.height);
    final levels = [
      for (final (i, side) in _sides.indexed)
        if (i == 0 || side < longest) _Edges(picture.within(side), longest),
    ];
    final printer = Printer(picture);

    final found = <_Match>[];
    _addBest(found, [
      for (final edges in levels)
        for (var width = _narrowest; width <= _widest; width += 2)
          ...edges.outlines(width, least: 0.52),
    ], printer);
    if (found.isEmpty) return const [];

    // Now that the size is known, fainter outlines count too.
    final width = _usualWidth(found);
    final edges = levels.lastWhere(
      (edges) => width / edges.scale >= _narrowest,
      orElse: () => levels.first,
    );
    _addBest(found, [
      for (final by in const [-1, 0, 1])
        ...edges.outlines(width / edges.scale + by, least: 0.22),
    ], printer);
    // A Leader is often larger than the others, and may be hard to tell from
    // what is behind it.
    _addBest(found, [
      for (final edges in levels)
        for (var wide = _narrowest; wide <= _widest; wide += 2)
          if (wide * edges.scale > width * 1.15)
            for (final outline in edges.outlines(wide, least: 0.2))
              if (!found.any((m) => m.area.sharedWith(outline.area) > 0.1))
                outline,
    ], printer);
    _addFromGrid(found, width, picture, edges, printer);
    found.sort((a, b) {
      final down = a.area.top - b.area.top;
      return down.abs() > width * 0.5
          ? down.sign.toInt()
          : (a.area.left - b.area.left).sign.toInt();
    });
    return [
      for (final match in found)
        (area: match.area, looksLike: _namesOf(match.closest)),
    ];
  }

  List<PrintMatch> _namesOf(List<({int index, double distance})> closest) {
    final seen = <String>{};
    return [
      for (final (:index, :distance) in closest)
        if (seen.add(_prints.cardIds[index]))
          (cardId: _prints.cardIds[index], distance: distance),
    ];
  }

  /// Adds the cards inside [outlines] to [found], the surest ones first.
  void _addBest(List<_Match> found, List<_Outline> outlines, Printer printer) {
    const most = 300;
    outlines.sort((a, b) => b.strength.compareTo(a.strength));
    final kept = <Area>[];
    for (final (:area, strength: _) in outlines) {
      if (kept.length == most) break;
      if (!kept.any((other) => _isSame(other, area)) &&
          !found.any((match) => match.area.sharedWith(area) > 0.5)) {
        kept.add(area);
      }
    }
    final matches = <_Match>[];
    for (final area in kept) {
      final match = _look(area, printer);
      if (match.distance < 0.7) {
        final better = _refine(match, printer);
        if (better.isClear) matches.add(better);
      }
    }
    matches.sort((a, b) => a.distance.compareTo(b.distance));
    for (final match in matches) {
      if (found.every((other) => other.area.sharedWith(match.area) < 0.3)) {
        found.add(match);
      }
    }
  }

  static bool _isSame(Area a, Area b) =>
      (a.left - b.left).abs() < a.width * 0.03 &&
      (a.top - b.top).abs() < a.width * 0.03 &&
      (a.width - b.width).abs() < a.width * 0.04;

  _Match _look(Area area, Printer printer) =>
      _Match(area, _prints.closest(printer.of(area)));

  /// Moves the edges of [match] to where the card looks most like its picture.
  _Match _refine(_Match match, Printer printer) {
    var area = match.area;
    final index = match.closest.first.index;
    var best = match.distance;
    for (final step in const [0.02, 0.01, 0.005]) {
      var hasMoved = true;
      for (var round = 0; hasMoved && round < 4; round++) {
        hasMoved = false;
        final by = area.width * step;
        for (final (x, y, w, h) in const [
          (1, 0, 0, 0),
          (-1, 0, 0, 0),
          (0, 1, 0, 0),
          (0, -1, 0, 0),
          (-0.5, -0.7, 1, 1.4),
          (0.5, 0.7, -1, -1.4),
          (0, -0.5, 0, 1),
          (0, 0.5, 0, -1),
        ]) {
          final moved = Area(
            area.left + x * by,
            area.top + y * by,
            area.width + w * by,
            area.height + h * by,
          );
          final distance = _prints.distance(printer.of(moved), index);
          if (distance < best - 0.001) {
            best = distance;
            area = moved;
            hasMoved = true;
          }
        }
      }
    }
    return _look(area, printer);
  }

  static double _usualWidth(List<_Match> found) {
    // The size that most of them have, because a Leader may be larger.
    var best = found.first.area.width;
    var most = 0;
    for (final match in found) {
      final near = found
          .where((o) => (o.area.width / match.area.width - 1).abs() < 0.04)
          .length;
      if (near > most) {
        most = near;
        best = match.area.width;
      }
    }
    final same = [
      for (final match in found)
        if ((match.area.width / best - 1).abs() < 0.04) match.area.width,
    ]..sort();
    return same[same.length ~/ 2];
  }

  /// Looks where the rows and columns of [found] cross.
  void _addFromGrid(
    List<_Match> found,
    double width,
    Raster picture,
    _Edges edges,
    Printer printer,
  ) {
    final height = width / cardShape;
    final usual = [
      for (final match in found)
        if ((match.area.width / width - 1).abs() < 0.05) match.area,
    ];
    if (usual.length < 3) return;
    final columns = _lines([for (final a in usual) a.left], width);
    final rows = _lines([for (final a in usual) a.top], height);
    final places = [
      for (final top in rows)
        for (final left in columns)
          if (Area(left, top, width, height) case final area
              when left > -width * 0.02 &&
                  top > -width * 0.02 &&
                  area.right < picture.width + width * 0.02 &&
                  area.bottom < picture.height + width * 0.02)
            area,
    ];
    bool isFree(Area area) =>
        found.every((other) => other.area.sharedWith(area) < 0.12);
    // Rows can lie close together, where some cards are in a stack and others
    // are not. So what is clear comes first.
    for (final area in places) {
      if (!isFree(area)) continue;
      final match = _refine(_look(area, printer), printer);
      if (match.isClear && match.area.sharedWith(area) > 0.9) found.add(match);
    }
    for (final area in places) {
      if (isFree(area) &&
          edges.strengthOf(area) > 0.3 &&
          edges.detailIn(area) > 0.1) {
        found.add(_look(area, printer));
      }
    }
  }

  /// The places where cards start, also of those between or beside [starts]
  /// that were not found.
  static List<double> _lines(List<double> starts, double size) {
    starts.sort();
    final lines = <List<double>>[];
    for (final start in starts) {
      if (lines.isEmpty || start - lines.last.last > size * 0.06) {
        lines.add([]);
      }
      lines.last.add(start);
    }
    final places = [for (final line in lines) line[line.length ~/ 2]];
    double? pitch;
    for (var i = 1; i < places.length; i++) {
      final gap = places[i] - places[i - 1];
      if (gap > size * 0.95 && gap < (pitch ?? size * 1.6)) pitch = gap;
    }
    if (pitch == null) return places;
    return [
      places.first - pitch,
      for (final (i, place) in places.indexed) ...[
        if (i > 0)
          for (
            var between = places[i - 1] + pitch;
            between < place - pitch * 0.5;
            between += pitch
          )
            between,
        place,
      ],
      places.last + pitch,
    ];
  }
}

typedef _Outline = ({Area area, double strength});

class _Match(
  final Area area,
  final List<({int index, double distance})> closest,
) {
  double get distance => closest.isEmpty ? 9 : closest.first.distance;

  bool get isClear => _isClear([for (final match in closest) match.distance]);
}

/// Whether a part of a picture can only be the card that it [looksLike] most.
bool isClear(List<PrintMatch> looksLike) =>
    _isClear([for (final match in looksLike) match.distance]);

/// It looks just like that card, or much more like it than like any other.
bool _isClear(List<double> distances) => switch (distances) {
  [] => false,
  [final only] => only < 0.36,
  [final first, final second, ...] =>
    first < 0.36 && second - first > 0.06 ||
        first < 0.5 && second - first > 0.12 ||
        first < 0.56 && second - first > 0.2,
};

/// Where a picture changes from one pixel to the next.
class _Edges {
  _Edges(Raster picture, int longest)
    : scale = longest / math.max(picture.width, picture.height),
      width = picture.width,
      height = picture.height,
      _down = Int32List(picture.width * (picture.height + 1)),
      _across = Int32List((picture.width + 1) * picture.height) {
    final upright = Uint8List(width * height);
    final level = Uint8List(width * height);
    for (final layer in [picture.light, picture.blue, picture.red]) {
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = y * width + x;
          if (x > 0) {
            final change = (layer[i] - layer[i - 1]).abs();
            if (change > upright[i]) upright[i] = math.min(change, _most);
          }
          if (y > 0) {
            final change = (layer[i] - layer[i - width]).abs();
            if (change > level[i]) level[i] = math.min(change, _most);
          }
        }
      }
    }
    // An edge may lie one pixel beside where a card should end.
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final i = y * width + x;
        var most = upright[i];
        if (x > 0 && upright[i - 1] > most) most = upright[i - 1];
        if (x < width - 1 && upright[i + 1] > most) most = upright[i + 1];
        _down[i + width] = _down[i] + most;
        most = level[i];
        if (y > 0 && level[i - width] > most) most = level[i - width];
        if (y < height - 1 && level[i + width] > most) most = level[i + width];
        _across[y * (width + 1) + x + 1] = _across[y * (width + 1) + x] + most;
      }
    }
  }

  /// A stronger edge counts no more than this.
  static const _most = 36;

  /// How much larger the whole picture is.
  final double scale;
  final int width;
  final int height;

  /// The sums of upright edges from the top, and of level ones from the left.
  final Int32List _down;
  final Int32List _across;

  double _upright(int x, int top, int bottom) => x <= 0 || x >= width
      // The edge of the picture is as good as one in it.
      ? 0.5
      : (_down[bottom * width + x] - _down[top * width + x]) /
            ((bottom - top) * _most);

  double _level(int y, int left, int right) => y <= 0 || y >= height
      ? 0.5
      : (_across[y * (width + 1) + right] - _across[y * (width + 1) + left]) /
            ((right - left) * _most);

  /// How clear the outline of [whole] is, from 0 to 1.
  double strengthOf(Area whole) {
    final area = whole.scaled(1 / scale);
    final left = area.left.round().clamp(0, width - 2);
    final right = area.right.round().clamp(left + 2, width);
    final top = area.top.round().clamp(0, height - 2);
    final bottom = area.bottom.round().clamp(top + 2, height);
    final corner = (area.width * 0.08).round();
    if (right - left <= 2 * corner || bottom - top <= 2 * corner) return 0;
    final sides = [
      _upright(left, top + corner, bottom - corner),
      _upright(right, top + corner, bottom - corner),
      _level(top, left + corner, right - corner),
      _level(bottom, left + corner, right - corner),
    ];
    return _strength(sides[0], sides[1], sides[2], sides[3]);
  }

  /// How much there is to see in [whole], from 0 for nothing to 1.
  double detailIn(Area whole) {
    final area = whole.scaled(1 / scale);
    final top = area.top.round().clamp(0, height - 1);
    final bottom = area.bottom.round().clamp(top + 1, height);
    const lines = 12;
    var sum = 0.0;
    for (var i = 1; i <= lines; i++) {
      final x = area.left + area.width * i / (lines + 1);
      sum += _upright(x.round().clamp(1, width - 1), top, bottom);
    }
    return sum / lines;
  }

  static double _strength(double a, double b, double c, double d) =>
      (a + b + c + d) / 8 + math.min(math.min(a, b), math.min(c, d)) / 2;

  /// All outlines of cards that are [cardWidth] wide and at least as clear as
  /// [least].
  List<_Outline> outlines(double cardWidth, {required double least}) {
    final w = cardWidth.round();
    final h = (cardWidth / cardShape).round();
    final corner = (cardWidth * 0.08).round();
    final step = math.max(1, w ~/ 60);
    // Of those in almost the same place, only the clearest one.
    final cell = w ~/ 10;
    final across = width ~/ cell + 1;
    final best = <int, _Outline>{};
    // With one side as weak as this, the others cannot make up for it.
    final weakest = math.max(0.06, (least - 0.375) / 0.625);
    for (var y = 0; y + h <= height; y += step) {
      for (var x = 0; x + w <= width; x += step) {
        final left = _upright(x, y + corner, y + h - corner);
        if (left < weakest) continue;
        final right = _upright(x + w, y + corner, y + h - corner);
        if (right < weakest) continue;
        final top = _level(y, x + corner, x + w - corner);
        if (top < weakest) continue;
        final bottom = _level(y + h, x + corner, x + w - corner);
        if (bottom < weakest) continue;
        final strength = _strength(left, right, top, bottom);
        final place = y ~/ cell * across + x ~/ cell;
        if (strength < (best[place]?.strength ?? least)) continue;
        best[place] = (
          area: Area(x * scale, y * scale, w * scale, h * scale),
          strength: strength,
        );
      }
    }
    return [...best.values];
  }
}
