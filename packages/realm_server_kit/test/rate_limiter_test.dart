import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:test/test.dart';

void main() {
  test('limits each key and resets when the window ends', () {
    var now = DateTime.utc(2030);
    final limiter = RateLimiter(maxRequests: 2, clock: () => now);
    expect(
      [for (var i = 0; i < 3; i++) limiter.allowKey('a')],
      [true, true, false],
    );
    expect(limiter.allowKey('b'), isTrue);
    now = now.add(const Duration(minutes: 1));
    expect(limiter.allowKey('a'), isTrue);
  });

  test('says whether there is room without counting', () {
    var now = DateTime.utc(2030);
    final limiter = RateLimiter(maxRequests: 1, clock: () => now);
    expect(
      [for (var i = 0; i < 3; i++) limiter.hasRoom('a')],
      [true, true, true],
    );
    limiter.allowKey('a');
    expect(limiter.hasRoom('a'), isFalse);
    expect(limiter.hasRoom('b'), isTrue);
    now = now.add(const Duration(minutes: 1));
    expect(limiter.hasRoom('a'), isTrue);
  });

  test('does not lock clients out when the clock is set back', () {
    var now = DateTime.utc(2030);
    final limiter = RateLimiter(maxRequests: 1, clock: () => now);
    expect(limiter.allowKey('a'), isTrue);
    now = now.subtract(const Duration(days: 1));
    expect(limiter.allowKey('a'), isTrue);
  });

  test('groups IPv6 by /64 and keeps IPv4 apart', () {
    String key(String address) => RateLimiter.addressKey(address);
    expect(key('2001:db8:1:2::1'), key('2001:db8:1:2:ffff::9'));
    expect(key('2001:db8:1:2::1'), isNot(key('2001:db8:1:3::1')));
    expect(key('::ffff:192.0.2.1'), '192.0.2.1');
    expect(key('192.0.2.1'), isNot(key('192.0.2.2')));
  });

  test('rejects a limit below one', () {
    expect(() => RateLimiter(maxRequests: 0), throwsArgumentError);
  });
}
