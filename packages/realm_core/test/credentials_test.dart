import 'package:realm_core/realm_core.dart';
import 'package:test/test.dart';

void main() {
  test('the length limits count characters', () {
    expect(checkNewPassword('tr0ub4dor&3'), PasswordProblem.tooShort);
    expect(checkNewPassword('tr0ub4dor&3x'), isNull);
    // 11 emoji are 22 UTF-16 units.
    expect(
      checkNewPassword('🍺🍷🥨🍕🍔🍟🌭🍿🧀🥗🍝'),
      PasswordProblem.tooShort,
    );
    final long = List.generate(128, (i) => i % 7 * i % 10).join();
    expect(checkNewPassword(long), isNull);
    expect(checkNewPassword('${long}a'), PasswordProblem.tooLong);
  });

  test('refuses what an attacker tries first', () {
    for (final password in [
      ...[
        'password1234',
        'Password-2026',
        'P A S S W O R D 1 2 3',
        'geslo1234567',
      ],
      ...['aaaaaaaaaaaa', 'abcabcabcabc', '121212121212', 'abcdefghijkl'],
      ...['123456789012', '210987654321', 'qwertyuiopas', 'Qwertzuiop123'],
      ...['1q2w3e4r5t6y', 'administrator', 'correct horse battery staple'],
      ...['P@ssw0rd1234', 'P@ssword2026', r'P@$$w0rd1234', 'Pa55word!!!!'],
      ...['            ', '!!!!!!!!!!!!', 'ana.novak@example.com'],
    ]) {
      expect(
        checkNewPassword(password, email: 'Ana.Novak@example.com'),
        PasswordProblem.tooCommon,
        reason: password,
      );
    }
    for (final password in [
      ...['kava ob petih zjutraj', 'Žlikrofi brez drobtin', 'x7#Lq9!vRt2@'],
      ...['my password is a longer sentence', 'ana.novak@example.org'],
    ]) {
      expect(
        checkNewPassword(password, email: 'ana.novak@example.com'),
        isNull,
        reason: password,
      );
    }
  });

  test('an email address has one form', () {
    expect(
      normalizeEmail(' Ana.Novak+bar@Example.COM\n'),
      'ana.novak+bar@example.com',
    );
    expect(normalizeEmail('${'a' * 242}@example.com'), hasLength(254));
    for (final input in [
      ...['', 'ana', '@example.com', 'ana@', 'a@b@c', 'a b@example.com'],
      ...[
        'žana@example.com',
        'ana@example.com\u0000',
        '${'a' * 243}@example.com',
      ],
      // The Kelvin sign turns into an ASCII k in lower case.
      'ma\u212Ao@example.com',
    ]) {
      expect(normalizeEmail(input), isNull, reason: input);
    }
  });
}
