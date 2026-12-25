import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Money _eur(int cents) => Money(minorUnits: cents, currencyCode: 'EUR');

final _start = StartOnlinePaymentRequest(
  tokens: [.random()],
  amount: _eur(460),
  email: 'guest@example.com',
  languageCode: 'sl',
);

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test("a guest's bill survives the trip", () {
    for (final status in [null, ...OnlinePaymentStatus.values]) {
      final mine = MyBillDto(
        GuestBillDto(total: _eur(760), due: _eur(460), onlinePayment: status),
      );
      final sent = getMyBill.decodeResponse(_wire(mine.toJson()));
      expect(sent, mine);
      expect(sent.hashCode, mine.hashCode);
    }
    final takeaway = GuestBillDto(
      total: _eur(760),
      due: _eur(460),
      isTakeaway: true,
    );
    expect(GuestBillDto.fromJson(_wire(takeaway.toJson())), takeaway);
    expect(takeaway, isNot(GuestBillDto(total: _eur(760), due: _eur(460))));
    const none = MyBillDto(null);
    expect(getMyBill.decodeResponse(_wire(none.toJson())), none);
  });

  test('a damaged bill names the field', () {
    final json = GuestBillDto(total: _eur(760), due: _eur(460)).toJson();
    for (final (key, value, field) in [
      ('total', 760, 'total'),
      ('due', null, 'due'),
      ('onlinePayment', 'lost', 'status'),
    ]) {
      expect(
        () => GuestBillDto.fromJson({...json, key: value}),
        _refuses(field),
      );
    }
  });

  test('a request to pay survives the trip', () {
    final sent = startOnlinePayment.decodeRequest(_wire(_start.toJson()));
    expect(sent.tokens, _start.tokens);
    expect(
      (sent.amount, sent.email, sent.languageCode),
      (_eur(460), 'guest@example.com', 'sl'),
    );
  });

  test('refuses a request to pay that makes no sense', () {
    for (final (key, value, field) in [
      ('tokens', <Object?>[], 'tokens'),
      ('tokens', List.filled(21, _start.tokens.single.toJson()), 'tokens'),
      ('amount', _eur(0).toJson(), 'amount'),
      ('email', 'nobody', 'email'),
      ('email', ' Guest@example.com', 'email'),
      ('languageCode', 'SLO', 'languageCode'),
    ]) {
      expect(
        () => StartOnlinePaymentRequest.fromJson({
          ..._start.toJson(),
          key: value,
        }),
        _refuses(field),
      );
    }
  });

  test('only leads to a safe payment page', () {
    final started = StartedOnlinePaymentDto(
      Uri.parse('https://pay.example.com/p?id=1&sh=a%2Bb'),
    );
    final sent = startOnlinePayment.decodeResponse(_wire(started.toJson()));
    expect(sent.redirectUrl, started.redirectUrl);
    for (final bad in ['javascript:alert(1)', 'http://pay.example.com/', '']) {
      expect(
        () => StartedOnlinePaymentDto.fromJson({'redirectUrl': bad}),
        _refuses('redirectUrl'),
      );
    }
  });
}
