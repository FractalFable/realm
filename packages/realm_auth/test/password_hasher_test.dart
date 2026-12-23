import 'package:realm_auth/realm_auth.dart';
import 'package:test/test.dart';

void main() {
  const hasher = PasswordHasher();

  // From the reference implementation's own tests (phc-winner-argon2, test.c).
  const reference =
      r'$argon2id$v=19$m=65536,t=2,p=1$c29tZXNhbHQ'
      r'$CTFhFdXPJO1aFaMaO6Mm5c8y7cJHAph8ArZWb2GRPPc';

  test('agrees with the reference implementation', () async {
    expect(await hasher.verify('password', reference), isTrue);
    expect(await hasher.verify('Password', reference), isFalse);
    expect(hasher.needsRehash(reference), isTrue);
  });

  test('a hash fits its password only, and each has its own salt', () async {
    const password = 'Žlikrofi 🥟 brez drobtin';
    final [one, two] = await [
      hasher.hash(password),
      hasher.hash(password),
    ].wait;
    expect(one, startsWith(r'$argon2id$v=19$m=19456,t=2,p=1$'));
    expect(one, isNot(two));
    expect(hasher.needsRehash(one), isFalse);
    expect(await hasher.verify(password, one), isTrue);
    expect(await hasher.verify(password, two), isTrue);
    expect(await hasher.verify('$password ', one), isFalse);
    expect(await hasher.verify('', one), isFalse);
  });

  test('without a stored hash it does the same work and refuses', () async {
    final stored = await hasher.hash('kava ob petih zjutraj');
    Future<int> fastest(String? hash) async {
      final times = <int>[];
      for (var i = 0; i < 5; i++) {
        final watch = Stopwatch()..start();
        expect(await hasher.verify('wrong password', hash), isFalse);
        times.add(watch.elapsedMicroseconds);
      }
      return (times..sort()).first;
    }

    final missing = await fastest(null);
    final present = await fastest(stored);
    // Skipping the work would make it hundreds of times faster.
    expect(missing, greaterThan(present ~/ 3));
  });

  test('a damaged hash is an error that does not repeat it', () async {
    for (final damaged in [
      '',
      'kava',
      reference.replaceFirst('argon2id', 'argon2i'),
      reference.replaceFirst('v=19', 'v=16'),
      for (final cut in [1, 2, 30])
        reference.substring(0, reference.length - cut),
    ]) {
      await expectLater(
        hasher.verify('password', damaged),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(isNot(contains('c29tZXNhbHQ')), isNot(contains('CTFhFd'))),
          ),
        ),
      );
    }
  });
}
