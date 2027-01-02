// realm-allow-unused-file: the next PR adds the screen that uses it

import 'dart:math' as math;

import 'package:corsair_vision/corsair_vision.dart';
import 'package:meta/meta.dart';

import 'market_state.dart';

/// Where a row stands: in which screenshot, and at which place in it.
typedef RowPlace = ({int shot, int index});

/// A row of an order or a wants list, and the first place where it stands.
typedef PlacedRow = ({RowPlace place, MarketRow row});

/// One order or one wants list, which can take several screenshots.
@immutable
class const MarketGroup({
  required final MarketPageKind kind,
  required final List<int> shots,
  required final List<PlacedRow> rows,
  final int? statedCopies,
  final int? statedRows,
  final int? statedCents,
}) {
  int get copies => rows.fold(0, (sum, placed) => sum + placed.row.copies);

  int get cents => rows.fold(
    0,
    (sum, placed) => sum + placed.row.copies * (placed.row.cents ?? 0),
  );

  /// The rows that a person should look at.
  List<PlacedRow> get unclear => [
    for (final placed in rows)
      if (_isUnclear(placed.row)) placed,
  ];

  /// How many cards more Cardmarket says there are than were read.
  int get missingCopies => (statedCopies ?? copies) - copies;

  /// How many rows more Cardmarket says there are than were read.
  int get missingRows => (statedRows ?? rows.length) - rows.length;

  /// Whether the cards fit, but the prices do not. A row that the player added
  /// has none, and then nobody can say.
  bool get isPriceWrong =>
      missingCopies == 0 &&
      rows.every((placed) => placed.row.cents != null) &&
      statedCents != null &&
      statedCents != cents;

  /// Whether Cardmarket's own number of cards is in the picture.
  bool get isCounted => statedCopies != null;

  /// Whether everything is clear and confirmed by Cardmarket's own numbers.
  bool get isSure =>
      isCounted &&
      unclear.isEmpty &&
      missingCopies == 0 &&
      missingRows == 0 &&
      !isPriceWrong;
}

/// The orders and wants lists in [shots]. A screenshot without a head goes on
/// with the one before of its kind. Rows that are in both count once. The groups
/// whose first shots are in [order] come first.
///
/// What belongs together goes by what was read, so that no correction and no
/// move can change it.
List<MarketGroup> groupShots(
  List<MarketShot> shots, {
  List<int> order = const [],
}) {
  final parts = <_Part>[];
  final last = <MarketPageKind, _Part>{};
  for (final shot in shots.whereType<ShotReady>()) {
    final page = shot.page;
    final before = last[page.kind];
    final shared = before == null ? 0 : _shared(before.rows, page.rows);
    if (before != null &&
        (!page.isStart || before.goesOnWith(page, shared: shared))) {
      before.add(shot, shared: shared);
    } else {
      parts.add(last[page.kind] = _Part(shot));
    }
  }
  int rank(_Part part) {
    final at = order.indexOf(part.shots.first.id);
    return at < 0 ? order.length : at;
  }

  return [
    for (var i = 0; i <= order.length; i++)
      for (final part in parts)
        if (rank(part) == i) part.toGroup(),
  ];
}

/// A row, where it was read best, and everywhere where it stands.
typedef _ReadRow = ({RowPlace place, List<RowPlace> places, MarketRow row});

/// The screenshots of one group, and the rows that were read in them.
class _Part {
  _Part(ShotReady first) {
    add(first, shared: 0);
  }

  final List<ShotReady> shots = [];
  final List<_ReadRow> rows = [];

  MarketPageKind get _kind => shots.first.page.kind;

  /// A number at the top, which can be missing in some of the screenshots.
  int? _stated(int? Function(MarketPage page) valueOf) =>
      shots.map((shot) => valueOf(shot.page)).nonNulls.firstOrNull;

  /// Whether [page], which has a head too, shows the same order or list, because
  /// the player scrolled only a little. [shared] of its rows are here already.
  bool goesOnWith(MarketPage page, {required int shared}) {
    final stated = [
      (_stated((page) => page.statedCopies), page.statedCopies),
      (_stated((page) => page.statedRows), page.statedRows),
      (_stated((page) => page.statedCents), page.statedCents),
    ];
    // Something has to be the same, and nothing different.
    final known = stated.where((both) => both.$1 != null && both.$2 != null);
    if (shared == 0 ||
        known.isEmpty ||
        known.any((both) => both.$1 != both.$2)) {
      return false;
    }
    // Two decks can have the same cards, but nobody has two such orders.
    final copies = stated.first.$1 ?? stated.first.$2;
    return copies != null &&
            rows.fold(0, (sum, read) => sum + read.row.copies) < copies ||
        page.kind == .order && shared == page.rows.length;
  }

  void add(ShotReady shot, {required int shared}) {
    shots.add(shot);
    final start = rows.length - shared;
    for (final (index, row) in shot.page.rows.indexed) {
      final place = (shot: shot.id, index: index);
      if (index >= shared) {
        rows.add((place: place, places: [place], row: row));
        continue;
      }
      final (place: old, :places, row: before) = rows[start + index];
      final isBetter = _isUnclear(before) && !_isUnclear(row);
      final (best, other) = isBetter ? (row, before) : (before, row);
      rows[start + index] = (
        place: isBetter ? place : old,
        places: [...places, place],
        row: best.cents == null && other.cents != null
            ? best.withPrice(other)
            : best,
      );
    }
  }

  MarketGroup toGroup() {
    final fixes = {
      for (final shot in shots)
        for (final MapEntry(:key, :value) in shot.fixes.entries)
          (shot: shot.id, index: key): value,
    };
    final all = [
      ...rows,
      for (final shot in shots)
        for (final (i, row) in shot.added.indexed)
          if ((shot: shot.id, index: shot.page.rows.length + i) case final at)
            (place: at, places: [at], row: row),
    ];
    return MarketGroup(
      kind: _kind,
      shots: [for (final shot in shots) shot.id],
      rows: [
        for (final (:place, :places, :row) in all)
          if (places.where(fixes.containsKey).firstOrNull
              case final fixed?) ...[
            if (fixes[fixed] case final fix?) (place: fixed, row: fix),
          ] else
            (place: place, row: row),
      ],
      statedCopies: _stated((page) => page.statedCopies),
      statedRows: _stated((page) => page.statedRows),
      statedCents: _stated((page) => page.statedCents),
    );
  }
}

/// A price alone changes nothing.
bool _isUnclear(MarketRow row) =>
    row.doubts.any((doubt) => doubt != MarketDoubt.price);

/// How many rows at the end of [before] are those at the start of [after],
/// because the player did not scroll far enough. Rows that were hard to read or
/// cut off fit any, but not without as many others that are clear.
int _shared(List<_ReadRow> before, List<MarketRow> after) {
  for (var count = math.min(before.length, after.length); count > 0; count--) {
    final start = before.length - count;
    var clear = 0;
    var canBe = true;
    for (var i = 0; i < count && canBe; i++) {
      final a = before[start + i].row;
      canBe = _canBeSame(a, after[i]);
      if (_isClearlySame(a, after[i])) clear++;
    }
    if (canBe && clear * 2 >= count) return count;
  }
  return 0;
}

/// Also if both were as hard to read, but the same came out.
bool _isClearlySame(MarketRow a, MarketRow b) =>
    !_isUnclear(a) && !_isUnclear(b) ||
    a.cardId != null &&
        (a.cardId, a.version, a.copies) == (b.cardId, b.version, b.copies);

/// Whether [a] and [b] can be the same row in two screenshots.
bool _canBeSame(MarketRow a, MarketRow b) {
  bool fits(MarketDoubt doubt, Object? Function(MarketRow) valueOf) =>
      a.doubts.contains(doubt) ||
      b.doubts.contains(doubt) ||
      valueOf(a) == valueOf(b);
  return fits(.card, (row) => row.cardId) &&
      fits(.version, (row) => row.version) &&
      fits(.copies, (row) => row.copies) &&
      fits(.price, (row) => row.cents);
}

/// What becomes of one want.
@immutable
class const WantResult({
  required final int wanted,

  /// How many of them are ordered.
  required final int ordered,

  /// How many of them are still to buy for an earlier list that shares its
  /// cards.
  final int elsewhere = 0,
}) {
  /// The number that the list should have now. 0 means that it can go.
  int get left => wanted - ordered - elsewhere;
}

/// What is left to buy.
typedef MarketComparison = ({
  /// Nothing for a row whose card or number could not be read.
  Map<RowPlace, WantResult> wants,

  /// Ordered copies that no list wants, by card ID.
  Map<String, int> unused,
});

/// Takes the cards of all orders in [groups] off the wants lists.
///
/// Each ordered copy counts once, for the first list that wants it. If the lists
/// share their cards ([isShared]), it counts once in each of them, and so does
/// what is still to buy for another list. A want with a version takes only that
/// one, and comes before those that take any.
MarketComparison compareOrders(
  List<MarketGroup> groups, {
  required bool isShared,
}) {
  final stock = _Copies();
  final lists = <MarketGroup>[];
  for (final group in groups) {
    if (group.kind == .wants) {
      lists.add(group);
      continue;
    }
    for (final (place: _, :row) in group.rows) {
      if (row.cardId case final id?) stock.add((id, row.version), row.copies);
    }
  }
  final results = <RowPlace, WantResult>{};
  // What the lists still need, if they share their cards.
  final planned = _Copies();
  // What is taken already: by all lists, or by each of them if they share.
  final all = _Copies();
  final used = [
    for (final _ in lists)
      if (isShared) _Copies() else all,
  ];
  final usedPlans = [for (final _ in lists) _Copies()];
  for (final isExact in const [true, false]) {
    for (final (i, list) in lists.indexed) {
      for (final (:place, :row) in list.rows) {
        final id = row.cardId;
        // Without a number, nobody can say what is left.
        if (id == null || row.copies == 0) continue;
        if ((row.version != null) != isExact) continue;
        final key = (id, row.version);
        final ordered = stock.take(row.copies, key, used[i]);
        var open = row.copies - ordered;
        var elsewhere = 0;
        if (isShared) {
          elsewhere = planned.take(open, key, usedPlans[i]);
          open -= elsewhere;
          // Others can share it, but this list has used it for this row.
          planned.add(key, open);
          usedPlans[i].add(key, open);
        }
        results[place] = WantResult(
          wanted: row.copies,
          ordered: ordered,
          elsewhere: elsewhere,
        );
      }
    }
  }
  final unused = <String, int>{};
  for (final key in stock.keys) {
    final most = used.fold(0, (most, copies) => math.max(most, copies[key]));
    final free = stock[key] - most;
    if (free > 0) unused[key.$1] = (unused[key.$1] ?? 0) + free;
  }
  return (wants: results, unused: unused);
}

/// How many copies there are of each card and version.
class _Copies {
  final Map<(String, int?), int> _counts = {};

  Iterable<(String, int?)> get keys => _counts.keys;

  int operator []((String, int?) key) => _counts[key] ?? 0;

  void add((String, int?) key, int copies) => _counts[key] = this[key] + copies;

  /// Takes up to [count] copies of [wanted] that are not in [used] yet, and adds
  /// them there. Without a version, any will do. Returns how many there were.
  int take(int count, (String, int?) wanted, _Copies used) {
    var open = count;
    for (final key in keys) {
      if (key.$1 != wanted.$1 || wanted.$2 != null && key != wanted) continue;
      final taken = math.min(open, this[key] - used[key]);
      if (taken <= 0) continue;
      used.add(key, taken);
      open -= taken;
    }
    return count - open;
  }
}
