import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// What one person took from guests.
@immutable
class PersonTakingsDto({
  required final String accountId,

  /// `null` for an admin who has not said what they are called.
  required final String? displayName,

  /// How many payments [cash] and [card] are together.
  required final int payments,
  required final Money cash,

  /// Paid on the venue's own card terminal.
  required final Money card,
}) {
  this {
    if (payments < 1) {
      throw ArgumentError.value(payments, 'payments', 'Expected at least one.');
    }
    _checkCash(cash, 'cash', cash.currencyCode);
    _checkCash(card, 'card', cash.currencyCode);
  }

  /// Decodes a [PersonTakingsDto] from JSON.
  factory PersonTakingsDto.fromJson(Map<String, Object?> json) =>
      PersonTakingsDto(
        accountId: field(json, 'accountId'),
        displayName: field(json, 'displayName'),
        payments: field(json, 'payments'),
        cash: Money.fromJson(field(json, 'cash')),
        card: Money.fromJson(field(json, 'card')),
      );

  /// Serializes these takings to JSON.
  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'displayName': ?displayName,
    'payments': payments,
    'cash': cash.toJson(),
    'card': card.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is PersonTakingsDto &&
      other.accountId == accountId &&
      other.displayName == displayName &&
      other.payments == payments &&
      other.cash == cash &&
      other.card == card;

  @override
  int get hashCode => Object.hash(accountId, displayName, payments, cash, card);

  @override
  String toString() => 'PersonTakingsDto(${toJson()})';
}

/// Payments that belong together: of one report, or of none yet. There is at
/// least one, and all are in one currency.
@immutable
class TakingsDto({
  required List<PersonTakingsDto> people,

  /// When the first of the payments was recorded.
  required final DateTime firstAt,

  /// When the last of the payments was recorded.
  required final DateTime lastAt,

  /// The newest of the payments. Together with [cash] and [card] it says
  /// exactly which ones these are: a new payment has a higher id, and one that
  /// leaves for a report takes its money along.
  required final int lastPaymentId,
}) {
  this {
    if (people.isEmpty ||
        people.any((p) => p.cash.currencyCode != people.first.currencyCode)) {
      throw ArgumentError.value(
        people,
        'people',
        'Expected someone, and one currency.',
      );
    }
  }

  /// Decodes a [TakingsDto] from JSON.
  factory TakingsDto.fromJson(Map<String, Object?> json) => TakingsDto(
    people: listField(json, 'people', PersonTakingsDto.fromJson),
    firstAt: _time(json, 'firstAt'),
    lastAt: _time(json, 'lastAt'),
    lastPaymentId: field(json, 'lastPaymentId'),
  );

  /// Who took how much, by name.
  final List<PersonTakingsDto> people = List.unmodifiable(people);

  /// The currency of every payment.
  String get currencyCode => people.first.currencyCode;

  /// How many payments there are.
  int get payments => people.fold(0, (sum, person) => sum + person.payments);

  /// The cash that all [people] took.
  Money get cash =>
      people.map((person) => person.cash).reduce((sum, cash) => sum + cash);

  /// What all [people] took by card.
  Money get card =>
      people.map((person) => person.card).reduce((sum, card) => sum + card);

  /// Serializes these takings to JSON.
  Map<String, Object?> toJson() => {
    'people': [for (final person in people) person.toJson()],
    'firstAt': firstAt.toUtc().toIso8601String(),
    'lastAt': lastAt.toUtc().toIso8601String(),
    'lastPaymentId': lastPaymentId,
  };

  @override
  bool operator ==(Object other) =>
      other is TakingsDto &&
      listEquals(other.people, people) &&
      other.firstAt.isAtSameMomentAs(firstAt) &&
      other.lastAt.isAtSameMomentAs(lastAt) &&
      other.lastPaymentId == lastPaymentId;

  @override
  int get hashCode => Object.hash(Object.hashAll(people), lastPaymentId);

  @override
  String toString() => 'TakingsDto(${toJson()})';
}

/// What nobody has counted yet.
///
/// If guests paid in several currencies, this is the one that waits longest.
/// The next report is about the other.
@immutable
class const OpenTakingsDto({
  /// What the person who asks took, or `null` if there is nothing to count.
  required final TakingsDto? own,

  /// What everyone took, [own] included, or `null` if there is nothing.
  required final TakingsDto? everyone,
}) {
  /// Decodes an [OpenTakingsDto] from JSON.
  factory OpenTakingsDto.fromJson(Map<String, Object?> json) {
    TakingsDto? takings(CashReportScope scope) =>
        switch (field<Map<String, Object?>?>(json, scope.name)) {
          null => null,
          final value => .fromJson(value),
        };
    return OpenTakingsDto(own: takings(.own), everyone: takings(.everyone));
  }

  /// What a report for [scope] would cover.
  TakingsDto? of(CashReportScope scope) => switch (scope) {
    .own => own,
    .everyone => everyone,
  };

  /// Serializes these takings to JSON.
  Map<String, Object?> toJson() => {
    'own': ?own?.toJson(),
    'everyone': ?everyone?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is OpenTakingsDto && other.own == own && other.everyone == everyone;

  @override
  int get hashCode => Object.hash(own, everyone);
}

/// What someone counted at the end of a shift, next to what they should have.
@immutable
class CashReportDto({
  /// Counts up, so a later report has a higher one.
  required final int id,
  required final DateTime createdAt,
  required final CashReportScope scope,

  /// Who counted.
  required final String accountId,

  /// `null` for an admin who has not said what they are called.
  required final String? displayName,
  required final TakingsDto takings,

  /// The change that was there before the first payment.
  required final Money openingFloat,

  /// All the cash that was there in the end, [openingFloat] included.
  required final Money counted,
  required final String? note,
}) {
  this {
    _checkCash(openingFloat, 'openingFloat', takings.currencyCode);
    _checkCash(counted, 'counted', takings.currencyCode);
  }

  /// Decodes a [CashReportDto] from JSON.
  factory CashReportDto.fromJson(Map<String, Object?> json) => CashReportDto(
    id: field(json, 'id'),
    createdAt: _time(json, 'createdAt'),
    scope: .fromName(field(json, 'scope')),
    accountId: field(json, 'accountId'),
    displayName: field(json, 'displayName'),
    takings: TakingsDto.fromJson(field(json, 'takings')),
    openingFloat: Money.fromJson(field(json, 'openingFloat')),
    counted: Money.fromJson(field(json, 'counted')),
    note: field(json, 'note'),
  );

  /// The cash that should have been there.
  Money get expected => openingFloat + takings.cash;

  /// How much more than [expected] was there. Negative if some is missing.
  Money get difference => counted - expected;

  /// Serializes this report to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'scope': scope.name,
    'accountId': accountId,
    'displayName': ?displayName,
    'takings': takings.toJson(),
    'openingFloat': openingFloat.toJson(),
    'counted': counted.toJson(),
    'note': ?note,
  };

  @override
  bool operator ==(Object other) =>
      other is CashReportDto &&
      other.id == id &&
      other.createdAt.isAtSameMomentAs(createdAt) &&
      other.scope == scope &&
      other.accountId == accountId &&
      other.displayName == displayName &&
      other.takings == takings &&
      other.openingFloat == openingFloat &&
      other.counted == counted &&
      other.note == note;

  @override
  int get hashCode => Object.hash(id, takings, openingFloat, counted, note);

  @override
  String toString() => 'CashReportDto(${toJson()})';
}

/// Some reports, the newest first.
@immutable
class CashReportsDto({
  required List<CashReportDto> reports,

  /// Whether there are older ones than these.
  required final bool hasMore,
}) {
  /// Decodes a [CashReportsDto] from JSON.
  factory CashReportsDto.fromJson(Map<String, Object?> json) => CashReportsDto(
    reports: listField(json, 'reports', CashReportDto.fromJson),
    hasMore: field(json, 'hasMore'),
  );

  /// The newest first.
  final List<CashReportDto> reports = List.unmodifiable(reports);

  /// Serializes these reports to JSON.
  Map<String, Object?> toJson() => {
    'reports': [for (final report in reports) report.toJson()],
    'hasMore': hasMore,
  };

  @override
  bool operator ==(Object other) =>
      other is CashReportsDto &&
      listEquals(other.reports, reports) &&
      other.hasMore == hasMore;

  @override
  int get hashCode => Object.hash(Object.hashAll(reports), hasMore);
}

/// Asks for the newest reports.
@immutable
class const CashReportsRequest({
  /// Only reports with a lower id than this, or `null` for the newest of all.
  final int? before,
}) {
  /// Decodes a [CashReportsRequest] from JSON.
  factory CashReportsRequest.fromJson(Map<String, Object?> json) =>
      CashReportsRequest(before: field(json, 'before'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'before': ?before};
}

/// Hands in a count. Nobody can change it later.
@immutable
class SaveCashReportRequest({
  required final CashReportScope scope,

  /// The [TakingsDto.lastPaymentId] that the person saw. If this, [cash] or
  /// [card] is out of date, nothing is saved, because the count may be without
  /// the newest payment.
  required final int lastPaymentId,

  /// The cash that the person saw as taken.
  required final Money cash,

  /// What the person saw as paid by card.
  required final Money card,
  required final Money openingFloat,

  /// All the cash that is there, [openingFloat] included.
  required final Money counted,

  /// Such as why some of it is missing.
  required final String? note,
}) {
  this {
    _checkCash(cash, 'cash', cash.currencyCode);
    _checkCash(card, 'card', cash.currencyCode);
    _checkCash(openingFloat, 'openingFloat', cash.currencyCode);
    _checkCash(counted, 'counted', cash.currencyCode);
  }

  /// Decodes a [SaveCashReportRequest] from JSON.
  factory SaveCashReportRequest.fromJson(Map<String, Object?> json) =>
      SaveCashReportRequest(
        scope: .fromName(field(json, 'scope')),
        lastPaymentId: field(json, 'lastPaymentId'),
        cash: Money.fromJson(field(json, 'cash')),
        card: Money.fromJson(field(json, 'card')),
        openingFloat: Money.fromJson(field(json, 'openingFloat')),
        counted: Money.fromJson(field(json, 'counted')),
        note: field(json, 'note'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'scope': scope.name,
    'lastPaymentId': lastPaymentId,
    'cash': cash.toJson(),
    'card': card.toJson(),
    'openingFloat': openingFloat.toJson(),
    'counted': counted.toJson(),
    'note': ?note,
  };
}

extension on PersonTakingsDto {
  String get currencyCode => cash.currencyCode;
}

void _checkCash(Money money, String name, String currencyCode) {
  if (!isCashAmount(money) || money.currencyCode != currencyCode) {
    throw ArgumentError.value(money, name, 'Expected cash in $currencyCode.');
  }
}

DateTime _time(Map<String, Object?> json, String key) =>
    DateTime.tryParse(field(json, key)) ??
    (throw ArgumentError.value(json[key], key, 'Expected a time.'));
