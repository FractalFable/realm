import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _receipt = FiscalReceiptDto(
  billId: 'b1',
  version: 7,
  tableName: 'Terrace 4',
  total: Money(minorUnits: 1170, currencyCode: 'EUR'),
  closedAt: DateTime.utc(2030, 1, 2, 3),
  status: .stopped,
  problem: .refused,
  detail: 'Article 7 is disabled.',
);

FiscalSettingsDto _settings({
  bool isOn = true,
  String article = '42',
  String? online,
}) => FiscalSettingsDto(
  onlineMethodId: online,
  isOn: isOn,
  cashMethodId: '1',
  cardMethodId: '2',
  articleIds: {'beer': article},
);

Map<String, Object?> _json(Object value) =>
    jsonDecode(jsonEncode(value)) as Map<String, Object?>;

void main() {
  test('receipts survive JSON', () {
    final all = FiscalReceiptsDto(
      isOn: true,
      receipts: [
        _receipt,
        FiscalReceiptDto(
          billId: 'b2',
          version: 8,
          tableName: 'Eva',
          isTakeaway: true,
          total: _receipt.total,
          closedAt: _receipt.closedAt,
          status: .issued,
        ),
      ],
    );
    final decoded = FiscalReceiptsDto.fromJson(_json(all));
    expect(decoded, all);
    expect(decoded.hashCode, all.hashCode);
    expect(decoded, isNot(FiscalReceiptsDto(isOn: true, receipts: [_receipt])));
    expect(
      [for (final r in decoded.receipts) (r.needsStaff, r.isFinished)],
      [(true, false), (false, true)],
    );
  });

  test('corrections survive JSON', () {
    FiscalCorrectionDto correction(FiscalCorrectionKind kind, {String? code}) =>
        FiscalCorrectionDto(
          id: 3,
          kind: kind,
          billId: 'b1',
          tableName: 'Terrace 4',
          amount: _receipt.total,
          createdAt: _receipt.closedAt,
          officeCode: code,
          isTakeaway: code != null,
        );
    final all = FiscalReceiptsDto(
      isOn: true,
      receipts: const [],
      corrections: [
        correction(.undo, code: 'eor'),
        correction(.refund),
      ],
    );
    final decoded = getFiscalReceipts.decodeResponse(_json(all));
    expect(decoded, all);
    expect(decoded.hashCode, all.hashCode);
    expect(decoded, isNot(FiscalReceiptsDto(isOn: true, receipts: const [])));
    // An older server does not know them.
    final old = _json(all)..remove('corrections');
    expect(FiscalReceiptsDto.fromJson(old).corrections, isEmpty);
    final request = finishFiscalCorrection.decodeRequest(
      _json(const FinishFiscalCorrectionRequest(3)),
    );
    expect(request.id, 3);
    for (final (field, value) in [
      ('kind', 'gift'),
      ('createdAt', 'soon'),
      ('id', '3'),
    ]) {
      expect(
        () => FiscalCorrectionDto.fromJson({
          ..._json(correction(.undo)),
          field: value,
        }),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field)),
      );
    }
  });

  test('the setup survives JSON', () {
    FiscalSetupDto setup(FiscalSettingsDto settings) => FiscalSetupDto(
      settings: settings,
      articles: const [TillEntryDto(id: '42', name: 'Beer')],
      paymentMethods: const [TillEntryDto(id: '1', name: 'Cash')],
      problem: .unavailable,
      lastSalesDay: DateTime.utc(2026, 12, 23),
    );
    final decoded = FiscalSetupDto.fromJson(_json(setup(_settings())));
    expect(decoded, setup(_settings()));
    expect(decoded.hashCode, setup(_settings()).hashCode);
    expect(decoded, isNot(setup(_settings(isOn: false))));
    final online = _settings(online: '3');
    expect(online, isNot(_settings()));
    expect(FiscalSettingsDto.fromJson(_json(online)), online);
    expect(decoded, isNot(setup(_settings(article: '43'))));
    expect(decoded.lastSalesDay, DateTime.utc(2026, 12, 23));
    expect(decoded.withSettings(_settings()), decoded);
    expect(
      () => FiscalSetupDto.fromJson({
        ..._json(setup(_settings())),
        'lastSalesDay': 'yesterday',
      }),
      throwsFormatException,
    );
  });

  test('requests survive JSON', () {
    final retry = RetryFiscalReceiptRequest.fromJson(
      const RetryFiscalReceiptRequest(
        'b1',
        version: 7,
        isNotInTill: true,
      ).toJson(),
    );
    expect((retry.billId, retry.version, retry.isNotInTill), ('b1', 7, true));
    final byHand = FiscalReceiptByHandRequest.fromJson(
      const FiscalReceiptByHandRequest('b1', version: 7).toJson(),
    );
    expect((byHand.billId, byHand.version), ('b1', 7));
    final save = SaveFiscalSettingsRequest.fromJson(
      _json(
        SaveFiscalSettingsRequest(
          _settings(article: '43'),
          before: _settings(),
        ),
      ),
    );
    expect(save.settings, _settings(article: '43'));
    expect(save.before, _settings());
  });

  test('refuses what makes no sense', () {
    void expectRefused(Object? Function() decode, String name) => expect(
      decode,
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name)),
    );
    final settings = _json(_settings());
    expectRefused(
      () => FiscalSettingsDto.fromJson({...settings, 'cardMethodId': null}),
      'isOn',
    );
    expectRefused(
      () => FiscalSettingsDto.fromJson({
        ...settings,
        'articleIds': {'beer': 42},
      }),
      'articleIds',
    );
    expectRefused(
      () => FiscalReceiptDto.fromJson({..._json(_receipt), 'status': 'lost'}),
      'name',
    );
    expectRefused(
      () => FiscalReceiptDto.fromJson({..._json(_receipt), 'problem': 'x'}),
      'name',
    );
    expectRefused(
      () => FiscalReceiptDto.fromJson({..._json(_receipt), 'closedAt': 'now'}),
      'closedAt',
    );
  });
}
