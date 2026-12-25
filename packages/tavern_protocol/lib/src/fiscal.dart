import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// The fiscal receipt of a closed bill, and how far it is.
@immutable
class const FiscalReceiptDto({
  required final String billId,

  /// Changes with every try. See [RetryFiscalReceiptRequest.version].
  required final int version,

  /// Where the guests sat, such as `Terrace 4`, or who collected the order.
  required final String tableName,

  /// What they paid.
  required final Money total,
  required final DateTime closedAt,
  required final FiscalStatus status,

  /// Why it is late, or what staff have to do.
  final FiscalProblem? problem,

  /// More about the [problem], such as what the till said, in its own language.
  /// For [FiscalProblem.articles] the ids of the items, cut off if they are
  /// many.
  final String? detail,

  /// Whether [tableName] is the name of a guest who collected the order.
  final bool isTakeaway = false,
}) {
  /// Decodes a [FiscalReceiptDto] from JSON.
  factory FiscalReceiptDto.fromJson(Map<String, Object?> json) =>
      FiscalReceiptDto(
        billId: field(json, 'billId'),
        version: field(json, 'version'),
        tableName: field(json, 'tableName'),
        total: Money.fromJson(field(json, 'total')),
        closedAt:
            DateTime.tryParse(field(json, 'closedAt')) ??
            (throw ArgumentError.value(
              json['closedAt'],
              'closedAt',
              'Expected a time.',
            )),
        status: FiscalStatus.fromName(field(json, 'status')),
        problem: _problem(json),
        detail: field(json, 'detail'),
        isTakeaway: field<bool?>(json, 'isTakeaway') ?? false,
      );

  /// Whether nothing happens until a staff member does something.
  bool get needsStaff => status == .stopped;

  /// Whether there is nothing left to do.
  bool get isFinished => status == .issued || status == .byHand;

  /// Serializes this receipt to JSON.
  Map<String, Object?> toJson() => {
    'billId': billId,
    'version': version,
    'tableName': tableName,
    'total': total.toJson(),
    'closedAt': closedAt.toUtc().toIso8601String(),
    'status': status.name,
    'problem': problem?.name,
    'detail': detail,
    if (isTakeaway) 'isTakeaway': true,
  };

  @override
  bool operator ==(Object other) =>
      other is FiscalReceiptDto &&
      other.billId == billId &&
      other.version == version &&
      other.tableName == tableName &&
      other.total == total &&
      other.closedAt.isAtSameMomentAs(closedAt) &&
      other.status == status &&
      other.problem == problem &&
      other.detail == detail &&
      other.isTakeaway == isTakeaway;

  @override
  int get hashCode => Object.hash(billId, status, problem, detail);

  @override
  String toString() => 'FiscalReceiptDto($billId, ${status.name})';
}

/// Something that staff have to correct in the till themselves.
@immutable
class const FiscalCorrectionDto({
  required final int id,
  required final FiscalCorrectionKind kind,

  /// The bill of the receipt. Its first characters are in the till's comment.
  required final String billId,
  required final String tableName,

  /// The price on the receipt, or the money that went back.
  required final Money amount,

  /// When staff undid the payment or gave the money back.
  required final DateTime createdAt,

  /// The tax office's code on the receipt, unless staff made that themselves or
  /// it is not there yet.
  final String? officeCode,

  /// Whether [tableName] is the name of a guest who collected the order.
  final bool isTakeaway = false,
}) {
  /// Decodes a [FiscalCorrectionDto] from JSON.
  factory FiscalCorrectionDto.fromJson(Map<String, Object?> json) =>
      FiscalCorrectionDto(
        id: field(json, 'id'),
        kind: FiscalCorrectionKind.fromName(field(json, 'kind')),
        billId: field(json, 'billId'),
        tableName: field(json, 'tableName'),
        amount: Money.fromJson(field(json, 'amount')),
        createdAt:
            DateTime.tryParse(field(json, 'createdAt')) ??
            (throw ArgumentError.value(
              json['createdAt'],
              'createdAt',
              'Expected a time.',
            )),
        officeCode: field(json, 'officeCode'),
        isTakeaway: field<bool?>(json, 'isTakeaway') ?? false,
      );

  /// Serializes this correction to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'billId': billId,
    'tableName': tableName,
    'amount': amount.toJson(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    'officeCode': officeCode,
    if (isTakeaway) 'isTakeaway': true,
  };

  @override
  bool operator ==(Object other) =>
      other is FiscalCorrectionDto &&
      other.id == id &&
      other.kind == kind &&
      other.billId == billId &&
      other.tableName == tableName &&
      other.amount == amount &&
      other.createdAt.isAtSameMomentAs(createdAt) &&
      other.officeCode == officeCode &&
      other.isTakeaway == isTakeaway;

  @override
  int get hashCode => Object.hash(id, kind, billId, tableName, amount);
}

/// Says that staff have made a correction in the till.
@immutable
class const FinishFiscalCorrectionRequest(
  /// The [FiscalCorrectionDto.id].
  final int id,
) {
  /// Decodes a [FinishFiscalCorrectionRequest] from JSON.
  factory FinishFiscalCorrectionRequest.fromJson(Map<String, Object?> json) =>
      FinishFiscalCorrectionRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

/// The receipts that staff may have to look at.
@immutable
class FiscalReceiptsDto({
  /// Whether the till makes a receipt for each bill that closes now.
  required final bool isOn,
  required List<FiscalReceiptDto> receipts,
  List<FiscalCorrectionDto> corrections = const [],
}) {
  /// Decodes a [FiscalReceiptsDto] from JSON.
  factory FiscalReceiptsDto.fromJson(Map<String, Object?> json) =>
      FiscalReceiptsDto(
        isOn: field(json, 'isOn'),
        receipts: listField(json, 'receipts', FiscalReceiptDto.fromJson),
        corrections: json['corrections'] == null
            ? const []
            : listField(json, 'corrections', FiscalCorrectionDto.fromJson),
      );

  /// First those that wait for staff, then the others that are not finished,
  /// then the latest that are.
  final List<FiscalReceiptDto> receipts = List.unmodifiable(receipts);

  /// What staff still have to correct in the till, oldest first.
  final List<FiscalCorrectionDto> corrections = List.unmodifiable(corrections);

  /// Serializes these receipts to JSON.
  Map<String, Object?> toJson() => {
    'isOn': isOn,
    'receipts': [for (final receipt in receipts) receipt.toJson()],
    'corrections': [for (final entry in corrections) entry.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is FiscalReceiptsDto &&
      other.isOn == isOn &&
      listEquals(other.receipts, receipts) &&
      listEquals(other.corrections, corrections);

  @override
  int get hashCode =>
      Object.hash(isOn, Object.hashAll(receipts), Object.hashAll(corrections));
}

/// Sends a bill to the till again, or tries sooner.
@immutable
class const RetryFiscalReceiptRequest(
  final String billId, {

  /// The version of the receipt that the staff member decided about. If the
  /// till has been asked again since, they have to look again.
  required final int version,

  /// Whether a staff member has looked in the till, and the sale is not there.
  /// Needed after [FiscalProblem.unclear], or the guest gets two receipts.
  required final bool isNotInTill,
}) {
  /// Decodes a [RetryFiscalReceiptRequest] from JSON.
  factory RetryFiscalReceiptRequest.fromJson(Map<String, Object?> json) =>
      RetryFiscalReceiptRequest(
        field(json, 'billId'),
        version: field(json, 'version'),
        isNotInTill: field(json, 'isNotInTill'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'billId': billId,
    'version': version,
    'isNotInTill': isNotInTill,
  };
}

/// Says that staff take care of a bill in the till themselves, so that it is not
/// sent any more. They must not make a receipt there before this is accepted.
@immutable
class const FiscalReceiptByHandRequest(
  final String billId, {

  /// The version of the receipt that the staff member decided about. If the
  /// till has been asked again since, it may have the sale by now.
  required final int version,
}) {
  /// Decodes a [FiscalReceiptByHandRequest] from JSON.
  factory FiscalReceiptByHandRequest.fromJson(Map<String, Object?> json) =>
      FiscalReceiptByHandRequest(
        field(json, 'billId'),
        version: field(json, 'version'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'billId': billId, 'version': version};
}

/// Something that the till has: an article, or a way to pay.
@immutable
class const TillEntryDto({
  required final String id,
  required final String name,
}) {
  /// Decodes a [TillEntryDto] from JSON.
  factory TillEntryDto.fromJson(Map<String, Object?> json) =>
      TillEntryDto(id: field(json, 'id'), name: field(json, 'name'));

  /// Serializes this entry to JSON.
  Map<String, Object?> toJson() => {'id': id, 'name': name};

  @override
  bool operator ==(Object other) =>
      other is TillEntryDto && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'TillEntryDto($id, $name)';
}

/// How the till is set up.
@immutable
class FiscalSettingsDto({
  required final bool isOn,

  /// The till's ids for the ways to pay. Both are needed before it is on.
  required final String? cashMethodId,
  required final String? cardMethodId,
  required Map<String, String> articleIds,

  /// The till's id for money that guests paid online. Without it, bills with
  /// such payments wait for staff.
  final String? onlineMethodId,
}) {
  this {
    if (isOn && (cashMethodId == null || cardMethodId == null)) {
      throw ArgumentError.value(isOn, 'isOn', 'Expected both ways to pay.');
    }
  }

  /// Decodes [FiscalSettingsDto] from JSON.
  factory FiscalSettingsDto.fromJson(Map<String, Object?> json) =>
      FiscalSettingsDto(
        isOn: field(json, 'isOn'),
        cashMethodId: field(json, 'cashMethodId'),
        cardMethodId: field(json, 'cardMethodId'),
        onlineMethodId: field(json, 'onlineMethodId'),
        articleIds: {
          for (final MapEntry(:key, :value) in field<Map<String, Object?>>(
            json,
            'articleIds',
          ).entries)
            key: value is String
                ? value
                : throw ArgumentError.value(
                    value,
                    'articleIds',
                    'Expected String.',
                  ),
        },
      );

  /// The till's article for each item on the menu that has one.
  final Map<String, String> articleIds = Map.unmodifiable(articleIds);

  /// Serializes these settings to JSON.
  Map<String, Object?> toJson() => {
    'isOn': isOn,
    'cashMethodId': cashMethodId,
    'cardMethodId': cardMethodId,
    'onlineMethodId': onlineMethodId,
    'articleIds': articleIds,
  };

  @override
  bool operator ==(Object other) =>
      other is FiscalSettingsDto &&
      other.isOn == isOn &&
      other.cashMethodId == cashMethodId &&
      other.cardMethodId == cardMethodId &&
      other.onlineMethodId == onlineMethodId &&
      other.articleIds.length == articleIds.length &&
      other.articleIds.entries.every((e) => articleIds[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    isOn,
    cashMethodId,
    cardMethodId,
    onlineMethodId,
    articleIds.length,
  );
}

/// Replaces the settings.
@immutable
class const SaveFiscalSettingsRequest(
  final FiscalSettingsDto settings, {

  /// The settings that the admin has seen and changed. If there are others by
  /// now, they have to look again.
  required final FiscalSettingsDto before,
}) {
  /// Decodes a [SaveFiscalSettingsRequest] from JSON.
  factory SaveFiscalSettingsRequest.fromJson(Map<String, Object?> json) =>
      SaveFiscalSettingsRequest(
        FiscalSettingsDto.fromJson(field(json, 'settings')),
        before: FiscalSettingsDto.fromJson(field(json, 'before')),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'settings': settings.toJson(),
    'before': before.toJson(),
  };
}

/// The settings, and what the till offers to choose from.
@immutable
class FiscalSetupDto({
  required final FiscalSettingsDto settings,
  required List<TillEntryDto> articles,
  required List<TillEntryDto> paymentMethods,

  /// Why the till did not say what it has. The lists are empty then.
  final FiscalProblem? problem,

  /// The last day with sales that Tavern has read from this till, if there is
  /// one. Only its date counts, in the till's time zone.
  final DateTime? lastSalesDay,
}) {
  /// Decodes a [FiscalSetupDto] from JSON.
  factory FiscalSetupDto.fromJson(Map<String, Object?> json) => FiscalSetupDto(
    settings: FiscalSettingsDto.fromJson(field(json, 'settings')),
    articles: listField(json, 'articles', TillEntryDto.fromJson),
    paymentMethods: listField(json, 'paymentMethods', TillEntryDto.fromJson),
    problem: _problem(json),
    lastSalesDay: switch (field<String?>(json, 'lastSalesDay')) {
      null => null,
      final day =>
        DateTime.tryParse('${day}T00:00:00Z') ??
            (throw FormatException('Expected a day.', day)),
    },
  );

  /// The same till with other [settings].
  FiscalSetupDto withSettings(FiscalSettingsDto settings) => FiscalSetupDto(
    settings: settings,
    articles: articles,
    paymentMethods: paymentMethods,
    problem: problem,
    lastSalesDay: lastSalesDay,
  );

  /// What the till can sell.
  final List<TillEntryDto> articles = List.unmodifiable(articles);

  /// The ways to pay that the till knows.
  final List<TillEntryDto> paymentMethods = List.unmodifiable(paymentMethods);

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'settings': settings.toJson(),
    'articles': [for (final article in articles) article.toJson()],
    'paymentMethods': [for (final method in paymentMethods) method.toJson()],
    'problem': problem?.name,
    'lastSalesDay': lastSalesDay?.toIso8601String().substring(0, 10),
  };

  @override
  bool operator ==(Object other) =>
      other is FiscalSetupDto &&
      other.lastSalesDay == lastSalesDay &&
      other.settings == settings &&
      listEquals(other.articles, articles) &&
      listEquals(other.paymentMethods, paymentMethods) &&
      other.problem == problem;

  @override
  int get hashCode => Object.hash(settings, problem, articles.length);
}

FiscalProblem? _problem(Map<String, Object?> json) =>
    switch (field<String?>(json, 'problem')) {
      null => null,
      final name => FiscalProblem.fromName(name),
    };
