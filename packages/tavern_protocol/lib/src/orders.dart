import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'tables.dart';

/// How many of one menu item a guest wants, all with the same options.
@immutable
class OrderItemRequest({
  required final String itemId,
  required final int quantity,

  /// The ids of the options that the guest picked, in any order.
  Set<String> optionIds = const {},
}) {
  this {
    if (optionIds.length > maxOptionGroupsPerItem * maxOptionsPerGroup) {
      throw ArgumentError.value(optionIds.length, 'optionIds', 'Too many.');
    }
    if (quantity < 1 || quantity > maxOrderQuantity) {
      throw ArgumentError.value(quantity, 'quantity', 'Out of range.');
    }
  }

  /// Decodes an [OrderItemRequest] from JSON.
  factory OrderItemRequest.fromJson(Map<String, Object?> json) =>
      OrderItemRequest(
        itemId: field(json, 'itemId'),
        quantity: field(json, 'quantity'),
        optionIds: listFieldOrEmpty<String, String>(
          json,
          'optionIds',
          (id) => id,
        ).toSet(),
      );

  /// What the guest picked.
  final Set<String> optionIds = Set.unmodifiable(optionIds);

  /// Whether [other] is the same item with the same options.
  bool isLike(OrderItemRequest other) =>
      other.itemId == itemId &&
      other.optionIds.length == optionIds.length &&
      other.optionIds.containsAll(optionIds);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'itemId': itemId,
    'quantity': quantity,
    if (optionIds.isNotEmpty) 'optionIds': [...optionIds],
  };

  @override
  bool operator ==(Object other) =>
      other is OrderItemRequest && isLike(other) && other.quantity == quantity;

  @override
  int get hashCode =>
      Object.hash(itemId, quantity, Object.hashAllUnordered(optionIds));
}

/// A guest's order, as their app sends it.
@immutable
class PlaceOrderRequest({
  /// Made by the app. Sending the same one again never orders twice.
  required final OrderToken token,
  required List<OrderItemRequest> items,

  /// What the guest wrote for the staff, or `null`.
  required final String? note,

  /// What the app showed as the total. The server computes its own, and refuses
  /// the order if they differ, so that nobody pays more than they saw.
  required final Money expectedTotal,

  /// From the QR code on the table, or `null` for a takeaway order.
  final TableCode? tableCode,

  /// Who collects a takeaway order, or `null` for one to a table.
  final String? pickupName,

  /// What the guest read in the venue, or `null` if the app did not ask. Only
  /// for an order to a table.
  final VenueCode? venueCode,
}) {
  this {
    if ((tableCode == null) == (pickupName == null)) {
      throw ArgumentError(
        'Expected either a table or who collects the order.',
        'tableCode',
      );
    }
    _checkPickupName(pickupName);
    if (venueCode != null && tableCode == null) {
      throw ArgumentError('Only for an order to a table.', 'venueCode');
    }
    _checkItems(items);
  }

  /// Decodes a [PlaceOrderRequest] from JSON.
  factory PlaceOrderRequest.fromJson(Map<String, Object?> json) =>
      PlaceOrderRequest(
        tableCode: switch (json['tableCode']) {
          null => null,
          final code => TableCode.fromJson(code),
        },
        pickupName: field(json, 'pickupName'),
        venueCode: switch (json['venueCode']) {
          null => null,
          final code => VenueCode.fromJson(code),
        },
        token: OrderToken.fromJson(json['token']),
        items: listField(json, 'items', OrderItemRequest.fromJson),
        note: field(json, 'note'),
        expectedTotal: Money.fromJson(field(json, 'expectedTotal')),
      );

  /// What to bring, each item once with the same options.
  final List<OrderItemRequest> items = List.unmodifiable(items);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tableCode': ?tableCode?.toJson(),
    'pickupName': ?pickupName,
    'venueCode': ?venueCode?.toJson(),
    'token': token.toJson(),
    'items': [for (final item in items) item.toJson()],
    'note': ?note,
    'expectedTotal': expectedTotal.toJson(),
  };
}

/// An order that a staff member takes, for guests at a table or for somebody
/// without one.
@immutable
class TakeOrderRequest({
  /// Made by the app. Sending the same one again never orders twice.
  required final OrderToken token,

  required List<OrderItemRequest> items,

  /// What the bar and the kitchen should know, or `null`.
  required final String? note,

  /// What the app showed as the total. The server computes its own, and refuses
  /// the order if they differ, so that staff never tell guests a wrong price.
  required final Money expectedTotal,

  /// The table's id, which guests don't know, or `null` without a table.
  final String? tableId,

  /// Who gets an order without a table, or `null` for one to a table.
  final String? pickupName,
}) {
  this {
    if ((tableId == null) == (pickupName == null)) {
      throw ArgumentError(
        'Expected either a table or who gets the order.',
        'tableId',
      );
    }
    _checkPickupName(pickupName);
    _checkItems(items);
  }

  /// Decodes a [TakeOrderRequest] from JSON.
  factory TakeOrderRequest.fromJson(Map<String, Object?> json) =>
      TakeOrderRequest(
        token: OrderToken.fromJson(json['token']),
        tableId: field(json, 'tableId'),
        pickupName: field(json, 'pickupName'),
        items: listField(json, 'items', OrderItemRequest.fromJson),
        note: field(json, 'note'),
        expectedTotal: Money.fromJson(field(json, 'expectedTotal')),
      );

  /// What to bring, each item once with the same options.
  final List<OrderItemRequest> items = List.unmodifiable(items);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'token': token.toJson(),
    'tableId': ?tableId,
    'pickupName': ?pickupName,
    'items': [for (final item in items) item.toJson()],
    'note': ?note,
    'expectedTotal': expectedTotal.toJson(),
  };
}

void _checkPickupName(String? name) {
  if (name != null && normalizePickupName(name) != name) {
    throw ArgumentError('Expected one short line.', 'pickupName');
  }
}

void _checkItems(List<OrderItemRequest> items) {
  if (items.isEmpty || items.length > maxOrderLines) {
    throw ArgumentError.value(items.length, 'items', 'Out of range.');
  }
  if (items.any((item) => items.where(item.isLike).length > 1)) {
    throw ArgumentError('Name each item once with the same options.', 'items');
  }
}

/// One item in an order, with the name and price it had at that time.
@immutable
class const OrderLineDto({
  required final LocalizedText name,
  required final int quantity,

  /// With what the options add.
  required final Money unitPrice,

  /// What the guest picked, in the order of the menu.
  final List<LocalizedText> options = const [],

  /// What [unitPrice] would be without a discount, or `null` if there is none.
  final Money? fullPrice,

  /// How much staff have taken off, in percent, or `null` for nothing. A happy
  /// hour is not in it.
  final int? percentOff,

  /// What [unitPrice] was before [percentOff], or `null` if nothing is off.
  final Money? orderedPrice,

  /// Which line of its order this is, for [RemoveOrderItemRequest]. It stays the
  /// same when other lines go away. `null` for what is not on the order.
  final int? position,
}) {
  /// Decodes an [OrderLineDto] from JSON.
  factory OrderLineDto.fromJson(Map<String, Object?> json) => OrderLineDto(
    name: LocalizedText.fromJson(field(json, 'name')),
    quantity: field(json, 'quantity'),
    unitPrice: Money.fromJson(field(json, 'unitPrice')),
    options: listFieldOrEmpty(json, 'options', LocalizedText.fromJson),
    fullPrice: switch (field<Map<String, Object?>?>(json, 'fullPrice')) {
      null => null,
      final price => Money.fromJson(price),
    },
    percentOff: field(json, 'percentOff'),
    orderedPrice: switch (field<Map<String, Object?>?>(json, 'orderedPrice')) {
      null => null,
      final price => Money.fromJson(price),
    },
    position: field(json, 'position'),
  );

  /// Serializes this line to JSON.
  Map<String, Object?> toJson() => {
    'name': name.toJson(),
    'quantity': quantity,
    'unitPrice': unitPrice.toJson(),
    'options': [for (final option in options) option.toJson()],
    'fullPrice': ?fullPrice?.toJson(),
    'percentOff': ?percentOff,
    'orderedPrice': ?orderedPrice?.toJson(),
    'position': ?position,
  };

  /// This line with another [quantity].
  OrderLineDto withQuantity(int quantity) => OrderLineDto(
    name: name,
    quantity: quantity,
    unitPrice: unitPrice,
    options: options,
    fullPrice: fullPrice,
    percentOff: percentOff,
    orderedPrice: orderedPrice,
    position: position,
  );

  /// This line after staff have taken [percent] off what it cost when it was
  /// ordered. With 0 it costs as much as then.
  OrderLineDto withPercentOff(int percent) {
    final ordered = orderedPrice ?? unitPrice;
    final now = priceWithPercentOff(ordered, percent);
    final full = fullPrice ?? ordered;
    return OrderLineDto(
      name: name,
      quantity: quantity,
      unitPrice: now,
      options: options,
      fullPrice: full == now ? null : full,
      percentOff: percent == 0 ? null : percent,
      orderedPrice: percent == 0 ? null : ordered,
      position: position,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OrderLineDto &&
      other.name == name &&
      other.quantity == quantity &&
      other.unitPrice == unitPrice &&
      other.fullPrice == fullPrice &&
      other.percentOff == percentOff &&
      other.orderedPrice == orderedPrice &&
      other.position == position &&
      listEquals(other.options, options);

  @override
  int get hashCode => Object.hash(
    name,
    quantity,
    unitPrice,
    fullPrice,
    percentOff,
    orderedPrice,
    position,
    Object.hashAll(options),
  );
}

/// An order, as staff and the guest who placed it see it.
@immutable
class OrderDto({
  required final String id,

  /// Short, for talking about it. It counts up over all tables.
  required final int number,

  /// The table as it was called when the order came in, or who collects it.
  required final GuestTableDto table,
  required final OrderStatus status,
  required final DateTime placedAt,
  required List<OrderLineDto> lines,
  required final String? note,

  /// Computed by the server.
  required final Money total,

  /// The name of the staff member who took the order, or their email address if
  /// they have none. It is `null` if a guest placed it, or if the account is
  /// gone.
  final String? takenBy,
  List<OrderLineDto> removed = const [],
}) {
  /// Decodes an [OrderDto] from JSON.
  factory OrderDto.fromJson(Map<String, Object?> json) => OrderDto(
    id: field(json, 'id'),
    number: field(json, 'number'),
    table: GuestTableDto.fromJson(field(json, 'table')),
    status: OrderStatus.fromName(field(json, 'status')),
    placedAt:
        DateTime.tryParse(field(json, 'placedAt')) ??
        (throw ArgumentError.value(
          json['placedAt'],
          'placedAt',
          'Expected a time.',
        )),
    lines: listField(json, 'lines', OrderLineDto.fromJson),
    note: field(json, 'note'),
    total: Money.fromJson(field(json, 'total')),
    takenBy: field(json, 'takenBy'),
    removed: listFieldOrEmpty(json, 'removed', OrderLineDto.fromJson),
  );

  /// In the order in which the guest saw them.
  final List<OrderLineDto> lines = List.unmodifiable(lines);

  /// What staff have taken off the order since it came in. It is not in [lines]
  /// or [total] any more. Empty for an order that was cancelled as a whole.
  final List<OrderLineDto> removed = List.unmodifiable(removed);

  /// Serializes this order to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'number': number,
    'table': table.toJson(),
    'status': status.name,
    'placedAt': placedAt.toUtc().toIso8601String(),
    'lines': [for (final line in lines) line.toJson()],
    'note': ?note,
    'total': total.toJson(),
    'takenBy': ?takenBy,
    if (removed.isNotEmpty)
      'removed': [for (final line in removed) line.toJson()],
  };

  /// Copies this order with another status.
  OrderDto withStatus(OrderStatus status) => OrderDto(
    id: id,
    number: number,
    table: table,
    status: status,
    placedAt: placedAt,
    lines: lines,
    note: note,
    total: total,
    takenBy: takenBy,
    removed: removed,
  );

  @override
  bool operator ==(Object other) =>
      other is OrderDto &&
      other.id == id &&
      other.number == number &&
      other.table == table &&
      other.status == status &&
      other.placedAt.isAtSameMomentAs(placedAt) &&
      listEquals(other.lines, lines) &&
      other.note == note &&
      other.total == total &&
      other.takenBy == takenBy &&
      listEquals(other.removed, removed);

  @override
  int get hashCode => Object.hash(id, status, Object.hashAll(lines));

  @override
  String toString() => 'OrderDto(#$number, ${status.name})';
}

/// Several orders, oldest first.
@immutable
class OrderListDto(List<OrderDto> orders) {
  /// Decodes an [OrderListDto] from JSON.
  factory OrderListDto.fromJson(Map<String, Object?> json) =>
      OrderListDto(listField(json, 'orders', OrderDto.fromJson));

  /// Oldest first.
  final List<OrderDto> orders = List.unmodifiable(orders);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'orders': [for (final order in orders) order.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is OrderListDto && listEquals(other.orders, orders);

  @override
  int get hashCode => Object.hashAll(orders);
}

/// Asks for the orders that belong to these tokens. Unknown ones are left out.
@immutable
class MyOrdersRequest(List<OrderToken> tokens) {
  this {
    if (tokens.length > maxTokens) {
      throw ArgumentError.value(tokens.length, 'tokens', 'Too many.');
    }
  }

  /// Decodes a [MyOrdersRequest] from JSON.
  factory MyOrdersRequest.fromJson(Map<String, Object?> json) =>
      MyOrdersRequest(listField(json, 'tokens', OrderToken.fromJson));

  /// The most tokens in one request.
  static const maxTokens = 20;

  /// What the guest's app has kept.
  final List<OrderToken> tokens = List.unmodifiable(tokens);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tokens': [for (final token in tokens) token.toJson()],
  };
}

/// Moves an order on.
@immutable
class const SetOrderStatusRequest(
  final String id, {
  required final OrderStatus status,
}) {
  /// Decodes a [SetOrderStatusRequest] from JSON.
  factory SetOrderStatusRequest.fromJson(Map<String, Object?> json) =>
      SetOrderStatusRequest(
        field(json, 'id'),
        status: OrderStatus.fromName(field(json, 'status')),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'status': status.name};
}

/// Takes pieces of one item off an order, such as after a mistake.
///
/// If nothing is left then, the order is cancelled, also if it was served.
/// Sending the same one again removes nothing more.
@immutable
class RemoveOrderItemRequest({
  required final String orderId,

  /// The [OrderLineDto.position].
  required final int position,

  /// How many to remove.
  required final int quantity,

  /// How many there were on the screen, so that two people who correct the same
  /// mistake do not remove it twice.
  required final int seen,
}) {
  this {
    if (seen < 1 || seen > maxOrderQuantity) {
      throw ArgumentError.value(seen, 'seen', 'Out of range.');
    }
    if (quantity < 1 || quantity > seen) {
      throw ArgumentError.value(quantity, 'quantity', 'Out of range.');
    }
    if (position < 0 || position >= maxOrderLines) {
      throw ArgumentError.value(position, 'position', 'Out of range.');
    }
  }

  /// Decodes a [RemoveOrderItemRequest] from JSON.
  factory RemoveOrderItemRequest.fromJson(Map<String, Object?> json) =>
      RemoveOrderItemRequest(
        orderId: field(json, 'orderId'),
        position: field(json, 'position'),
        quantity: field(json, 'quantity'),
        seen: field(json, 'seen'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'orderId': orderId,
    'position': position,
    'quantity': quantity,
    'seen': seen,
  };
}
