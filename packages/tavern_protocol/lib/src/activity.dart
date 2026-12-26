import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_core/tavern_core.dart';

import 'activity_change.dart';
import 'json_fields.dart';
import 'tables.dart';

/// What admins can narrow the activity log down to.
enum ActivityGroup {
  /// Discounts on open bills.
  discounts,

  /// Items and orders that count no more.
  removals,

  /// Money that went back to guests, and receipts that staff took care of.
  money,

  /// What staff said about the stock.
  stock,

  /// API keys for outside services.
  keys,

  /// The menu and its happy hours.
  menu,

  /// The venue's settings and tables.
  settings,

  /// The accounts of people who work here.
  staff;

  /// Parses an [ActivityGroup] from its [name].
  static ActivityGroup fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'group', 'Unknown ActivityGroup.'));
}

/// What somebody who works here did.
enum ActivityKind(
  /// Where admins find it.
  final ActivityGroup group,
) {
  /// Made something on a bill cost less, or with 0 percent as much as before.
  discount(.discounts),

  /// Took something off an order.
  itemRemoved(.removals),

  /// Cancelled an order.
  orderCancelled(.removals),

  /// Said that a payment never happened.
  paymentUndone(.money),

  /// Gave a guest money back for a bill that stays paid.
  refund(.money),

  /// Gave back what a guest paid online for nothing.
  excessReturned(.money),

  /// Said that they made a receipt in the till themselves. It is forgotten once
  /// somebody undoes the payment, which has an entry of its own.
  receiptByHand(.money),

  /// Said that they corrected a receipt in the till.
  receiptCorrected(.money),

  /// Counted what is in stock.
  stockCounted(.stock),

  /// Added a delivery to the stock.
  stockReceived(.stock),

  /// Opened the next container.
  stockOpened(.stock),

  /// Saved an API key.
  keySaved(.keys),

  /// Deleted an API key.
  keyDeleted(.keys),

  /// Put an item on the menu.
  menuItemAdded(.menu),

  /// Changed an item.
  menuItemChanged(.menu),

  /// Took an item off the menu for good.
  menuItemDeleted(.menu),

  /// Added a category.
  menuCategoryAdded(.menu),

  /// Changed a category.
  menuCategoryChanged(.menu),

  /// Deleted a category.
  menuCategoryDeleted(.menu),

  /// Added a group of choices or extras.
  optionGroupAdded(.menu),

  /// Changed such a group.
  optionGroupChanged(.menu),

  /// Deleted such a group.
  optionGroupDeleted(.menu),

  /// Marked an item or an option as sold out.
  soldOut(.menu),

  /// Marked one as available again.
  availableAgain(.menu),

  /// Brought in the menu from a spreadsheet.
  menuImported(.menu),

  /// Added a happy hour.
  happyHourAdded(.menu),

  /// Changed a happy hour.
  happyHourChanged(.menu),

  /// Deleted a happy hour.
  happyHourDeleted(.menu),

  /// Turned a feature on.
  featureOn(.settings),

  /// Turned a feature off.
  featureOff(.settings),

  /// Changed what a feature works with.
  featureChanged(.settings),

  /// Changed the venue's name, color or tagline.
  brandingChanged(.settings),

  /// Uploaded a logo.
  logoChanged(.settings),

  /// Took the logo away.
  logoDeleted(.settings),

  /// Changed the opening hours of a normal week.
  weeklyHoursChanged(.settings),

  /// Changed days with other opening hours.
  specialDaysChanged(.settings),

  /// Added a table.
  tableAdded(.settings),

  /// Changed the name or the zone of a table.
  tableChanged(.settings),

  /// Deleted a table.
  tableDeleted(.settings),

  /// Gave a table another QR code.
  tableCodeRenewed(.settings),

  /// Moved tables on the floor plan.
  floorPlanChanged(.settings),

  /// Changed the code that guests at a table need.
  venueCodeRenewed(.settings),

  /// Changed how sales go to the till.
  tillChanged(.settings),

  /// Added an account for somebody.
  staffAdded(.staff),

  /// Changed somebody's name.
  staffRenamed(.staff),

  /// Changed what somebody may do.
  staffRoleChanged(.staff),

  /// Blocked somebody from signing in.
  staffDisabled(.staff),

  /// Let somebody sign in again.
  staffEnabled(.staff),

  /// Made another invite link, so that the old password no longer works.
  staffInvitedAgain(.staff),

  /// Changed when unused sessions end.
  idleLimitChanged(.staff);

  /// Parses an [ActivityKind] from its [name].
  static ActivityKind fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'kind', 'Unknown ActivityKind.'));
}

/// One thing that somebody who works here did. What is `null` says nothing about
/// this [kind], or is no longer known.
@immutable
class const ActivityDto({
  /// Tells it apart from all others.
  required final String id,
  required final ActivityKind kind,
  required final DateTime at,

  /// Who did it: their name, or their email address if they have none.
  required final String? by,

  /// The table as it was called when the guests ordered.
  final GuestTableDto? table,

  /// The number of the order.
  final int? orderNumber,

  /// What the venue lost by it, as a negative amount, or got back by taking a
  /// discount back. For a receipt, what is on it or what was corrected. `null`
  /// for an order that was cancelled after a refund, which says it already.
  final Money? amount,

  /// The new discount. 0 takes an earlier one back.
  final int? percentOff,

  /// How many pieces a discount or a removal is about.
  final int? quantity,

  /// What a discount or a removal is about, if that is only one thing.
  final LocalizedText? item,

  /// How the guest had paid, or got the money back.
  final PaymentMethod? method,

  /// Why there was a refund.
  final String? reason,

  /// What is in stock.
  final String? stockName,

  /// How the stock changed: by the piece, or by the container and by what is in
  /// the open one.
  final StockLevel? stockChange,

  /// Whether [stockName] comes in containers to pour from.
  final bool isPoured = false,

  /// The service that a key is for.
  final IntegrationProvider? provider,

  /// What changed on the menu, in the settings, or about an account.
  final ActivityChangeDto? change,
}) {
  /// Decodes an [ActivityDto] from JSON.
  factory ActivityDto.fromJson(Map<String, Object?> json) {
    T? optional<S, T>(String key, T Function(S value) decode) =>
        switch (field<S?>(json, key)) {
          null => null,
          final value => decode(value),
        };
    return ActivityDto(
      id: field(json, 'id'),
      kind: .fromName(field(json, 'kind')),
      at:
          DateTime.tryParse(field(json, 'at')) ??
          (throw ArgumentError.value(json['at'], 'at', 'Expected a time.')),
      by: field(json, 'by'),
      table: optional('table', GuestTableDto.fromJson),
      orderNumber: field(json, 'orderNumber'),
      amount: optional('amount', Money.fromJson),
      percentOff: field(json, 'percentOff'),
      quantity: field(json, 'quantity'),
      item: optional('item', LocalizedText.fromJson),
      method: optional('method', PaymentMethod.fromName),
      reason: field(json, 'reason'),
      stockName: field(json, 'stockName'),
      stockChange: optional<int, StockLevel>(
        'inStock',
        (inStock) =>
            StockLevel(inStock: inStock, openMl: field(json, 'openMl')),
      ),
      isPoured: field<bool?>(json, 'isPoured') ?? false,
      provider: optional('provider', IntegrationProvider.fromName),
      change: optional('change', ActivityChangeDto.fromJson),
    );
  }

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'at': at.toUtc().toIso8601String(),
    'by': ?by,
    'table': ?table?.toJson(),
    'orderNumber': ?orderNumber,
    'amount': ?amount?.toJson(),
    'percentOff': ?percentOff,
    'quantity': ?quantity,
    'item': ?item?.toJson(),
    'method': ?method?.name,
    'reason': ?reason,
    'stockName': ?stockName,
    'inStock': ?stockChange?.inStock,
    'openMl': ?stockChange?.openMl,
    if (isPoured) 'isPoured': true,
    'provider': ?provider?.name,
    'change': ?change?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is ActivityDto &&
      other.id == id &&
      other.kind == kind &&
      other.at.isAtSameMomentAs(at) &&
      other.by == by &&
      other.table == table &&
      other.orderNumber == orderNumber &&
      other.amount == amount &&
      other.percentOff == percentOff &&
      other.quantity == quantity &&
      other.item == item &&
      other.method == method &&
      other.reason == reason &&
      other.stockName == stockName &&
      other.stockChange == stockChange &&
      other.isPoured == isPoured &&
      other.provider == provider &&
      other.change == change;

  @override
  int get hashCode =>
      Object.hash(id, kind, by, table, amount, stockChange, change);

  @override
  String toString() => 'ActivityDto($id, ${kind.name})';
}

/// Somebody whose activity admins can look at.
@immutable
class const ActivityPersonDto({
  required final String accountId,

  /// Their name, or their email address if they have none.
  required final String name,
}) {
  /// Decodes an [ActivityPersonDto] from JSON.
  factory ActivityPersonDto.fromJson(Map<String, Object?> json) =>
      ActivityPersonDto(
        accountId: field(json, 'accountId'),
        name: field(json, 'name'),
      );

  /// Serializes this person to JSON.
  Map<String, Object?> toJson() => {'accountId': accountId, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is ActivityPersonDto &&
      other.accountId == accountId &&
      other.name == name;

  @override
  int get hashCode => Object.hash(accountId, name);
}

/// A part of the activity log.
@immutable
class ActivityLogDto({
  required List<ActivityDto> entries,

  /// Where older ones start, for [ActivityLogRequest.after], or `null` if these
  /// are the oldest.
  required final String? next,
  required List<ActivityPersonDto> people,
}) {
  /// Decodes an [ActivityLogDto] from JSON. Leaves out entries of a kind that
  /// only a newer server knows, so that a page from before an update still works.
  factory ActivityLogDto.fromJson(Map<String, Object?> json) => ActivityLogDto(
    entries: [
      for (final entry in listField<Map<String, Object?>, Map<String, Object?>>(
        json,
        'entries',
        (it) => it,
      ))
        if (ActivityKind.values.asNameMap().containsKey(
          field<String>(entry, 'kind'),
        ))
          ActivityDto.fromJson(entry),
    ],
    next: field(json, 'next'),
    people: listField(json, 'people', ActivityPersonDto.fromJson),
  );

  /// The newest first.
  final List<ActivityDto> entries = List.unmodifiable(entries);

  /// Everybody who works here or has worked here, by name.
  final List<ActivityPersonDto> people = List.unmodifiable(people);

  /// Serializes this part to JSON.
  Map<String, Object?> toJson() => {
    'entries': [for (final entry in entries) entry.toJson()],
    'next': ?next,
    'people': [for (final person in people) person.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ActivityLogDto &&
      listEquals(other.entries, entries) &&
      other.next == next &&
      listEquals(other.people, people);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(entries), next, Object.hashAll(people));
}

/// Asks for a part of the activity log.
@immutable
class const ActivityLogRequest({
  /// Only this, or `null` for everything.
  final ActivityGroup? group,

  /// Only what this person did, or `null` for everyone.
  final String? accountId,

  /// The [ActivityLogDto.next] of the part before, with the same choices, or
  /// `null` for the newest.
  final String? after,
}) {
  /// Decodes an [ActivityLogRequest] from JSON.
  factory ActivityLogRequest.fromJson(Map<String, Object?> json) =>
      ActivityLogRequest(
        group: switch (field<String?>(json, 'group')) {
          null => null,
          final name => .fromName(name),
        },
        accountId: field(json, 'accountId'),
        after: field(json, 'after'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'group': ?group?.name,
    'accountId': ?accountId,
    'after': ?after,
  };

  @override
  bool operator ==(Object other) =>
      other is ActivityLogRequest &&
      other.group == group &&
      other.accountId == accountId &&
      other.after == after;

  @override
  int get hashCode => Object.hash(group, accountId, after);

  @override
  String toString() => 'ActivityLogRequest($group, $accountId, $after)';
}
