import 'dart:convert';

import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

const _browser = PushSubscriptionDto(
  endpoint: 'https://push.example.com/a',
  p256dh: 'BKey',
  auth: 'secret',
);

void main() {
  test('keys and subscriptions survive the trip', () {
    for (final key in const [PushKeyDto('BKey'), PushKeyDto(null)]) {
      final sent = getPushKey.decodeResponse(_wire(key.toJson()));
      expect((sent, sent.hashCode), (key, key.hashCode));
    }
    expect(const PushKeyDto('BKey'), isNot(const PushKeyDto(null)));
    final sent = subscribeToPush.decodeRequest(_wire(_browser.toJson()));
    expect((sent, sent.hashCode), (_browser, _browser.hashCode));
  });

  test('bad data is refused', () {
    for (final name in _browser.toJson().keys) {
      for (final bad in [null, 1]) {
        expect(
          () => PushSubscriptionDto.fromJson({..._browser.toJson(), name: bad}),
          throwsA(isA<ArgumentError>().having((e) => e.name, 'name', name)),
        );
      }
    }
    expect(() => PushKeyDto.fromJson({'publicKey': 1}), throwsArgumentError);
  });
}
