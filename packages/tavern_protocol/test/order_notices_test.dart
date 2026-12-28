import 'dart:convert';

import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

const _browser = PushSubscriptionDto(
  endpoint: 'https://push.example.com/a',
  p256dh: 'BKey',
  auth: 'secret',
);

OrderNoticesRequest _request(List<OrderToken> tokens) =>
    OrderNoticesRequest(tokens: tokens, browser: _browser, language: .sl);

void main() {
  test('a request survives the trip', () {
    final request = _request([.random(), .random()]);
    final json = jsonDecode(jsonEncode(request.toJson()));
    final sent = startOrderNotices.decodeRequest(json as Map<String, Object?>);
    expect(sent.tokens, request.tokens);
    expect(sent.browser, _browser);
    expect(sent.language, GuestLanguage.sl);
  });

  test('bad data is refused', () {
    final good = _request([.random()]).toJson();
    for (final bad in [
      {'tokens': null},
      {
        'tokens': ['short'],
      },
      {'browser': null},
      {'browser': <String, Object?>{}},
      {'language': null},
      {'language': 'xx'},
    ]) {
      expect(
        () => OrderNoticesRequest.fromJson({...good, ...bad}),
        throwsArgumentError,
        reason: '$bad',
      );
    }
    expect(
      () => _request(List.generate(21, (_) => .random())),
      throwsArgumentError,
    );
  });
}
