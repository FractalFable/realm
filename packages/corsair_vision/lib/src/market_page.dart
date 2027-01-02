import 'package:meta/meta.dart';

import 'raster.dart';

/// What a screenshot of Cardmarket shows.
enum MarketPageKind { order, wants }

/// What a person should look at in a [MarketRow].
enum MarketDoubt { card, version, copies, price }

/// A card of an order or of a wants list.
@immutable
class const MarketRow({
  /// The card, or `null` if nothing in the row is the number of a known one.
  required final String? cardId,

  /// The artwork, as in "(V.2)", or `null` if the row names none.
  required final int? version,

  /// 0 if that could not be read.
  required final int copies,

  /// The price of one copy. A wants list has none.
  final int? cents,

  /// What did not agree, or could not be read.
  final Set<MarketDoubt> doubts = const {},

  /// Where it is in the picture, or `null` if a person added it.
  final Area? area,

  /// Other cards that it may be.
  final List<String> others = const [],
}) {
  /// Decodes what [toJson] wrote.
  factory MarketRow.fromJson(Map<String, Object?> json) => MarketRow(
    cardId: json['cardId'] as String?,
    version: json['version'] as int?,
    copies: json['copies']! as int,
    cents: json['cents'] as int?,
    doubts: {
      for (final name in (json['doubts']! as List).cast<String>())
        MarketDoubt.values.byName(name),
    },
    area: switch (json['area']) {
      [final num left, final num top, final num width, final num height] =>
        Area(
          left.toDouble(),
          top.toDouble(),
          width.toDouble(),
          height.toDouble(),
        ),
      _ => null,
    },
    others: (json['others']! as List).cast(),
  );

  /// This row with the price of [other], which is the same one.
  MarketRow withPrice(MarketRow other) => MarketRow(
    cardId: cardId,
    version: version,
    copies: copies,
    cents: other.cents,
    doubts: {
      ...doubts.where((doubt) => doubt != MarketDoubt.price),
      if (other.doubts.contains(MarketDoubt.price)) .price,
    },
    area: area,
    others: others,
  );

  Map<String, Object?> toJson() => {
    'cardId': cardId,
    'version': version,
    'copies': copies,
    'cents': cents,
    'doubts': [for (final doubt in doubts) doubt.name],
    'area': switch (area) {
      final area? => [area.left, area.top, area.width, area.height],
      null => null,
    },
    'others': others,
  };
}

/// One screenshot of an order or of a wants list.
@immutable
class const MarketPage({
  required final MarketPageKind kind,

  /// Whether it has the head of an order or list. Otherwise, it goes on with the
  /// picture before.
  required final bool isStart,
  required final List<MarketRow> rows,

  /// How many cards Cardmarket says there are, in how many rows, and what all of
  /// them cost. Each is `null` if it is not in the picture.
  final int? statedCopies,
  final int? statedRows,
  final int? statedCents,
}) {
  /// Decodes what [toJson] wrote.
  factory MarketPage.fromJson(Map<String, Object?> json) => MarketPage(
    kind: MarketPageKind.values.byName(json['kind']! as String),
    isStart: json['isStart']! as bool,
    rows: [
      for (final row in (json['rows']! as List).cast<Map<String, Object?>>())
        MarketRow.fromJson(row),
    ],
    statedCopies: json['statedCopies'] as int?,
    statedRows: json['statedRows'] as int?,
    statedCents: json['statedCents'] as int?,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'isStart': isStart,
    'rows': [for (final row in rows) row.toJson()],
    'statedCopies': statedCopies,
    'statedRows': statedRows,
    'statedCents': statedCents,
  };
}
