import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// How much of something in stock one item on the menu takes.
@immutable
class const StockUseDto({
  /// The item on the menu.
  required final String itemId,

  /// For one serving: pieces, or millilitres from a container.
  required final int amount,
}) {
  /// Decodes a [StockUseDto] from JSON.
  factory StockUseDto.fromJson(Map<String, Object?> json) =>
      StockUseDto(itemId: field(json, 'itemId'), amount: field(json, 'amount'));

  /// Serializes this use to JSON.
  Map<String, Object?> toJson() => {'itemId': itemId, 'amount': amount};

  @override
  bool operator ==(Object other) =>
      other is StockUseDto && other.itemId == itemId && other.amount == amount;

  @override
  int get hashCode => Object.hash(itemId, amount);

  @override
  String toString() => 'StockUseDto($itemId, $amount)';
}

/// How much of something in stock a choice or an extra takes, on top of what its
/// item takes.
@immutable
class const StockOptionUseDto({
  required final String optionId,

  /// Each time that a guest picks it: pieces, or millilitres from a container.
  required final int amount,
}) {
  /// Decodes a [StockOptionUseDto] from JSON.
  factory StockOptionUseDto.fromJson(Map<String, Object?> json) =>
      StockOptionUseDto(
        optionId: field(json, 'optionId'),
        amount: field(json, 'amount'),
      );

  /// Serializes this use to JSON.
  Map<String, Object?> toJson() => {'optionId': optionId, 'amount': amount};

  @override
  bool operator ==(Object other) =>
      other is StockOptionUseDto &&
      other.optionId == optionId &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(optionId, amount);

  @override
  String toString() => 'StockOptionUseDto($optionId, $amount)';
}

/// How the venue gets more of something in stock.
@immutable
class const StockOrderingDto({
  /// Who delivers it, or `null` if nobody has said so.
  final String? supplier,

  /// How many pieces or full containers there should be after a delivery, or
  /// `null` if nobody has said so.
  final int? fillTo,
}) {
  /// Decodes a [StockOrderingDto] from JSON.
  factory StockOrderingDto.fromJson(Map<String, Object?> json) =>
      StockOrderingDto(
        supplier: field(json, 'supplier'),
        fillTo: field(json, 'fillTo'),
      );

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {'supplier': ?supplier, 'fillTo': ?fillTo};

  @override
  bool operator ==(Object other) =>
      other is StockOrderingDto &&
      other.supplier == supplier &&
      other.fillTo == fillTo;

  @override
  int get hashCode => Object.hash(supplier, fillTo);

  @override
  String toString() => 'StockOrderingDto($supplier, up to $fillTo)';
}

/// Something that the venue counts: pieces, such as bottles that are sold
/// whole, or containers to pour from, such as kegs.
@immutable
class StockItemDto({
  required final String id,
  required final String name,

  /// How much a full container holds, in millilitres. `null` for pieces.
  required final int? containerMl,

  /// How much there is, by what was counted and sold.
  required final StockLevel level,

  /// Staff should get more once only this many pieces or full containers are
  /// left.
  required final int lowAt,
  required List<StockUseDto> uses,
  List<StockOptionUseDto> optionUses = const [],

  /// How the venue gets more.
  final StockOrderingDto ordering = const StockOrderingDto(),
}) {
  /// Decodes a [StockItemDto] from JSON.
  factory StockItemDto.fromJson(Map<String, Object?> json) => StockItemDto(
    id: field(json, 'id'),
    name: field(json, 'name'),
    containerMl: field(json, 'containerMl'),
    level: StockLevel(
      inStock: field(json, 'inStock'),
      openMl: field(json, 'openMl'),
    ),
    lowAt: field(json, 'lowAt'),
    uses: listField(json, 'uses', StockUseDto.fromJson),
    optionUses: listFieldOrEmpty(
      json,
      'optionUses',
      StockOptionUseDto.fromJson,
    ),
    ordering: json['ordering'] == null
        ? const StockOrderingDto()
        : StockOrderingDto.fromJson(field(json, 'ordering')),
  );

  /// What takes from it when a guest orders.
  final List<StockUseDto> uses = List.unmodifiable(uses);

  /// Which choices and extras take from it too.
  final List<StockOptionUseDto> optionUses = List.unmodifiable(optionUses);

  /// Whether it is poured from containers, and not sold by the piece.
  bool get isPoured => containerMl != null;

  /// Whether staff should get more.
  bool get isLow => level.inStock <= lowAt;

  /// How many pieces or full containers to get, or `null` if nobody has said
  /// how many there should be. Fewer than none is a mistake in the estimate, so
  /// it counts as none.
  int? get missing {
    final fillTo = ordering.fillTo;
    final inStock = level.inStock < 0 ? 0 : level.inStock;
    return fillTo == null || fillTo <= inStock ? null : fillTo - inStock;
  }

  /// Whether the open container should be empty while there is a full one.
  bool get needsNext => isPoured && level.openMl <= 0 && level.inStock > 0;

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'containerMl': ?containerMl,
    'inStock': level.inStock,
    'openMl': level.openMl,
    'lowAt': lowAt,
    'uses': [for (final use in uses) use.toJson()],
    'optionUses': [for (final use in optionUses) use.toJson()],
    'ordering': ordering.toJson(),
  };

  /// Returns a copy with another [level].
  StockItemDto withLevel(StockLevel level) => StockItemDto(
    id: id,
    name: name,
    containerMl: containerMl,
    level: level,
    lowAt: lowAt,
    uses: uses,
    optionUses: optionUses,
    ordering: ordering,
  );

  @override
  bool operator ==(Object other) =>
      other is StockItemDto &&
      other.id == id &&
      other.name == name &&
      other.containerMl == containerMl &&
      other.level == level &&
      other.lowAt == lowAt &&
      listEquals(other.uses, uses) &&
      listEquals(other.optionUses, optionUses) &&
      other.ordering == ordering;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    containerMl,
    level,
    lowAt,
    Object.hashAll(uses),
    Object.hashAll(optionUses),
    ordering,
  );

  @override
  String toString() => 'StockItemDto($name, $level)';
}

/// Everything that the venue counts.
@immutable
class StockListDto(List<StockItemDto> items) {
  /// Decodes a [StockListDto] from JSON.
  factory StockListDto.fromJson(Map<String, Object?> json) =>
      StockListDto(listField(json, 'items', StockItemDto.fromJson));

  /// By name.
  final List<StockItemDto> items = List.unmodifiable(items);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'items': [for (final item in items) item.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is StockListDto && listEquals(other.items, items);

  @override
  int get hashCode => Object.hashAll(items);
}

/// Adds something to count, or changes it. How much there is stays as it was.
@immutable
class SaveStockItemRequest({
  /// What to change, or `null` for something new.
  required final String? id,
  required final String name,

  /// How much a full container holds, in millilitres, or `null` for pieces.
  /// Pieces cannot become containers later, or the other way around.
  required final int? containerMl,
  required final int lowAt,
  required List<StockUseDto> uses,
  List<StockOptionUseDto>? optionUses,

  /// How the venue gets more. `null` leaves it as it is, as an app does that
  /// does not know about it.
  final StockOrderingDto? ordering,
}) {
  /// Decodes a [SaveStockItemRequest] from JSON.
  factory SaveStockItemRequest.fromJson(Map<String, Object?> json) =>
      SaveStockItemRequest(
        id: field(json, 'id'),
        name: field(json, 'name'),
        containerMl: field(json, 'containerMl'),
        lowAt: field(json, 'lowAt'),
        uses: listField(json, 'uses', StockUseDto.fromJson),
        optionUses: json['optionUses'] == null
            ? null
            : listField(json, 'optionUses', StockOptionUseDto.fromJson),
        ordering: json['ordering'] == null
            ? null
            : StockOrderingDto.fromJson(field(json, 'ordering')),
      );

  /// Every use there is from now on, each item once.
  final List<StockUseDto> uses = List.unmodifiable(uses);

  /// The same for choices and extras. `null` leaves them as they are, as an
  /// app does that does not know about them.
  final List<StockOptionUseDto>? optionUses = optionUses == null
      ? null
      : List.unmodifiable(optionUses);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'name': name,
    'containerMl': ?containerMl,
    'lowAt': lowAt,
    'uses': [for (final use in uses) use.toJson()],
    if (optionUses case final uses?)
      'optionUses': [for (final use in uses) use.toJson()],
    'ordering': ?ordering?.toJson(),
  };
}

/// Says how much there really is.
@immutable
class const CountStockRequest(final String id, final StockLevel level) {
  /// Decodes a [CountStockRequest] from JSON.
  factory CountStockRequest.fromJson(Map<String, Object?> json) =>
      CountStockRequest(
        field(json, 'id'),
        StockLevel(
          inStock: field(json, 'inStock'),
          openMl: field(json, 'openMl'),
        ),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'inStock': level.inStock,
    'openMl': level.openMl,
  };
}

/// Adds what was delivered.
@immutable
class const ReceiveStockRequest(
  final String id, {

  /// How many pieces or full containers came.
  required final int count,
}) {
  /// Decodes a [ReceiveStockRequest] from JSON.
  factory ReceiveStockRequest.fromJson(Map<String, Object?> json) =>
      ReceiveStockRequest(field(json, 'id'), count: field(json, 'count'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'count': count};
}

/// Opens the next container, such as a new keg.
@immutable
class const OpenContainerRequest(
  final String id, {

  /// How many full ones there were before. If a colleague was faster, that is
  /// no longer so, and the server does not open another one.
  required final int inStock,
}) {
  /// Decodes an [OpenContainerRequest] from JSON.
  factory OpenContainerRequest.fromJson(Map<String, Object?> json) =>
      OpenContainerRequest(field(json, 'id'), inStock: field(json, 'inStock'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'inStock': inStock};
}

/// Names one thing in stock.
@immutable
class const StockIdRequest(final String id) {
  /// Decodes a [StockIdRequest] from JSON.
  factory StockIdRequest.fromJson(Map<String, Object?> json) =>
      StockIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}
