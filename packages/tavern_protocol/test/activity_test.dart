import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

final _discount = ActivityDto(
  id: 'discount:7',
  kind: .discount,
  at: DateTime.utc(2030, 1, 2, 3, 4),
  by: 'Ana',
  table: const GuestTableDto(name: '12', zone: 'Terrace'),
  amount: Money(minorUnits: -120, currencyCode: 'EUR'),
  percentOff: 20,
  quantity: 2,
  item: LocalizedText(const {'en': 'Lager', 'sl': 'Pivo'}),
);

final _change = ActivityChangeDto(
  item: LocalizedText(const {'en': 'Lager'}),
  oldItem: LocalizedText(const {'en': 'Pils'}),
  price: Money(minorUnits: 400, currencyCode: 'EUR'),
  oldPrice: Money(minorUnits: 380, currencyCode: 'EUR'),
  parts: const {.price, .name},
);

final _log = ActivityLogDto(
  entries: [
    _discount,
    ActivityDto(
      id: 'refund:3',
      kind: .refund,
      at: DateTime.utc(2030, 1, 2, 3),
      by: 'Ana',
      method: .cash,
      reason: 'Cold soup',
    ),
    ActivityDto(
      id: 'orderCancelled:4',
      kind: .orderCancelled,
      at: DateTime.utc(2030, 1, 2, 2),
      by: null,
      orderNumber: 8,
    ),
    ActivityDto(
      id: 'stockCounted:1',
      kind: .stockCounted,
      at: DateTime.utc(2030),
      by: 'Ana',
      stockName: 'Lager keg',
      stockChange: const StockLevel(inStock: -1, openMl: 500),
      isPoured: true,
    ),
    ActivityDto(
      id: 'keySaved:1',
      kind: .keySaved,
      at: DateTime.utc(2029),
      by: 'boss@example.com',
      provider: .payments,
    ),
    ActivityDto(
      id: 'menuChange:2',
      kind: .menuItemChanged,
      at: DateTime.utc(2028),
      by: 'Ana',
      change: _change,
    ),
    ActivityDto(
      id: 'menuChange:1',
      kind: .menuImported,
      at: DateTime.utc(2027),
      by: 'Ana',
      change: ActivityChangeDto(
        counts: (added: 1, changed: 2, removed: 3),
        happyHour: HappyHourDto(
          id: 'h1',
          days: const {.monday},
          hours: .parse(opens: '17:00', closes: '19:00'),
          percentOff: 50,
        ),
        feature: .weather,
        name: 'Ana',
        oldName: 'Anna',
        table: const GuestTableDto(name: '12', zone: 'Terrace'),
        oldTable: const GuestTableDto(name: '7', zone: null),
        days: [DateTime.utc(2026, 12, 26), DateTime.utc(2026, 12, 25)],
        role: .admin,
        minutes: 60,
      ),
    ),
  ],
  next: '1.keySaved:1',
  people: const [ActivityPersonDto(accountId: 'a1', name: 'Ana')],
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('the log survives the trip', () {
    final got = getActivityLog.decodeResponse(_wire(_log.toJson()));
    expect(got, _log);
    expect(got.hashCode, _log.hashCode);
    for (final request in const [
      ActivityLogRequest(),
      ActivityLogRequest(group: .stock, accountId: 'a1', after: '1.x:1'),
    ]) {
      expect(getActivityLog.decodeRequest(_wire(request.toJson())), request);
    }
  });

  test('leaves out what only a newer server knows', () {
    final entries = [for (final entry in _log.entries) entry.toJson()];
    final got = ActivityLogDto.fromJson(
      _wire({
        ..._log.toJson(),
        'entries': [
          {...entries.first, 'kind': 'danced'},
          ...entries,
        ],
      }),
    );
    expect(got, _log);
    expect(
      ActivityChangeDto.fromJson({
        ..._change.toJson(),
        'parts': ['taste', 'price', 'name'],
        'feature': 'karaoke',
      }),
      _change,
    );
  });

  test('refuses what it does not know', () {
    for (final (field, value) in [
      ('kind', 'danced'),
      ('at', 'yesterday'),
      ('percentOff', '20'),
      ('method', 'shells'),
      ('id', null),
    ]) {
      expect(
        () => ActivityDto.fromJson({..._discount.toJson(), field: value}),
        throwsArgumentError,
        reason: field,
      );
    }
    for (final (field, value) in [
      ('parts', [1]),
      ('item', 'Lager'),
      ('counts', {'added': 1}),
      ('days', ['2026-02-30']),
      ('role', 'king'),
      ('minutes', '60'),
    ]) {
      expect(
        () => ActivityChangeDto.fromJson({..._change.toJson(), field: value}),
        throwsArgumentError,
        reason: field,
      );
    }
    expect(
      () => ActivityLogRequest.fromJson(const {'group': 'gossip'}),
      throwsArgumentError,
    );
  });
}
