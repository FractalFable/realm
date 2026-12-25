import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('a note is one visible line, or nothing', () {
    expect(normalizeOrderNote('  no\n\nonions 🍺 '), 'no onions 🍺');
    expect(normalizeOrderNote('a\u202eb\u0000c'), 'abc');
    expect(normalizeOrderNote('a${String.fromCharCode(0xd800)}b'), 'ab');
    for (final empty in ['', ' \n', '\u200b', '\u0000', '\u3164', '\u2800']) {
      expect(normalizeOrderNote(empty), isNull);
    }
    expect(normalizeOrderNote('no\u200bnuts\u0085please'), 'nonuts please');
    // What is stored stays as it is when the server checks it again.
    expect(normalizeOrderNote('a \u200b b'), 'a b');
    expect(isOrderNoteShort('🍺' * 300), isTrue);
    expect(isOrderNoteShort('x' * 300), isTrue);
    expect(isOrderNoteShort('x' * 301), isFalse);
  });

  test('a guest who collects an order has a name on one line', () {
    expect(normalizePickupName(' Ana Novak '), 'Ana Novak');
    expect(normalizePickupName('x' * 40), 'x' * 40);
    for (final bad in ['', '  ', 'x' * 41, 'a\nb', 'a\u202eb']) {
      expect(normalizePickupName(bad), isNull);
    }
  });

  test('an order only moves forward, and stops at the end', () {
    bool can(OrderStatus from, OrderStatus to) => from.canBecome(to);
    expect(can(.placed, .accepted), isTrue);
    expect(can(.placed, .served), isTrue);
    expect(can(.ready, .cancelled), isTrue);
    expect(can(.ready, .accepted), isFalse);
    expect(can(.ready, .ready), isFalse);
    expect(can(.served, .cancelled), isFalse);
    expect(can(.cancelled, .served), isFalse);
  });

  test('an order token is random and does not print', () {
    final token = OrderToken.random();
    expect(token, isNot(OrderToken.random()));
    expect(OrderToken.fromJson(token.toJson()), token);
    expect('$token', isNot(contains(token.value)));
    for (final bad in [null, '', 'short', 'x' * 23, '${'x' * 21} ']) {
      expect(() => OrderToken.fromJson(bad), throwsArgumentError);
    }
  });
}
