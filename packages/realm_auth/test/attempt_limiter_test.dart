import 'package:realm_auth/realm_auth.dart';
import 'package:test/test.dart';

void main() {
  late DateTime now;
  late AttemptLimiter limiter;
  setUp(() {
    now = DateTime.utc(2030);
    limiter = AttemptLimiter(clock: () => now);
  });

  void wait(Duration time) => now = now.add(time);
  void fail(int times) {
    for (var i = 0; i < times; i++) {
      expect(limiter.begin('ana'), isNotNull, reason: 'attempt ${i + 1}');
    }
  }

  test('the fifth failure locks, and each further one for longer', () {
    fail(5);
    for (final seconds in [30, 60, 120, 240, 480, 900, 900, 900]) {
      wait(Duration(seconds: seconds - 1));
      expect(limiter.begin('ana'), isNull, reason: '$seconds');
      expect(limiter.begin('bor'), isNotNull);
      limiter.clear('bor');
      wait(const Duration(seconds: 1));
      fail(1);
    }
  });

  test('trying while locked does not make the lock longer', () {
    fail(5);
    for (var i = 0; i < 29; i++) {
      wait(const Duration(seconds: 1));
      expect(limiter.begin('ana'), isNull);
    }
    wait(const Duration(seconds: 1));
    expect(limiter.begin('ana'), isNotNull);
  });

  test('an hour without a failure clears it', () {
    fail(8 - 3);
    wait(const Duration(minutes: 59));
    fail(1);
    expect(limiter.begin('ana'), isNull);
    wait(const Duration(hours: 1));
    fail(5);
  });

  test('a success clears earlier failures', () {
    fail(4);
    limiter.begin('ana')!.succeed();
    fail(5);
    expect(limiter.begin('ana'), isNull);
    limiter.clear('ana');
    fail(5);
  });

  test('attempts at the same time cannot get past the limit', () {
    final attempts = [for (var i = 0; i < 20; i++) limiter.begin('ana')];
    expect(attempts.nonNulls, hasLength(5));
  });

  test('a cancelled attempt does not count', () {
    for (var i = 0; i < 20; i++) {
      limiter.begin('ana')!.cancel();
    }
    fail(4);
    limiter.begin('ana')!.cancel();
    fail(1);
    expect(limiter.begin('ana'), isNull);
  });

  test('cancelling keeps a lock that another attempt set', () {
    fail(3);
    final slow = limiter.begin('ana')!;
    fail(1);
    slow.cancel();
    expect(limiter.begin('ana'), isNull);
  });

  test('forgets the oldest keys first when there are too many', () {
    limiter = AttemptLimiter(clock: () => now, maxKeys: 2);
    fail(5);
    limiter
      ..begin('bor')
      ..begin('ana')
      ..begin('cene');
    expect(limiter.begin('ana'), isNull);
    limiter
      ..begin('dana')
      ..begin('eva');
    expect(limiter.begin('ana'), isNotNull);
  });

  test('cancelled attempts leave nothing behind', () {
    limiter = AttemptLimiter(clock: () => now, maxKeys: 2);
    fail(5);
    for (var i = 0; i < 10; i++) {
      limiter.begin('made up $i')!.cancel();
    }
    expect(limiter.begin('ana'), isNull);

    // Nor do they keep older failures alive.
    limiter.clear('ana');
    fail(4);
    wait(const Duration(minutes: 50));
    limiter.begin('ana')!.cancel();
    wait(const Duration(minutes: 10));
    fail(4);
    expect(limiter.begin('ana'), isNotNull);
  });

  test('setting the clock back does not lock anyone out for long', () {
    fail(5);
    wait(const Duration(days: -1));
    expect(limiter.begin('ana'), isNotNull);
  });
}
