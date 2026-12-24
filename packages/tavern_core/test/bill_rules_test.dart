import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('equal shares add up to the bill', () {
    for (final (due, people) in [(1000, 3), (1, 4), (999, 2), (0, 3), (5, 1)]) {
      var left = Money(minorUnits: due, currencyCode: 'EUR');
      final shares = <int>[];
      for (var i = people; i > 0; i--) {
        final share = equalShare(left, people: i);
        shares.add(share.minorUnits);
        left -= share;
      }
      expect(left.minorUnits, 0);
      expect(shares.first - shares.last, inInclusiveRange(0, 1));
    }
    expect(
      () => equalShare(Money(minorUnits: 1, currencyCode: 'EUR'), people: 0),
      throwsArgumentError,
    );
  });

  test('a payment key is random and checked', () {
    final key = PaymentKey.random();
    expect(key, isNot(PaymentKey.random()));
    expect(PaymentKey.fromJson(key.toJson()), key);
    for (final bad in [null, '', 'short', 'x' * 23, '${'x' * 21} ']) {
      expect(() => PaymentKey.fromJson(bad), throwsArgumentError);
    }
    expect(() => PaymentMethod.fromName('gold'), throwsArgumentError);
  });

  test('money goes back as it came, or in cash', () {
    expect(PaymentMethod.cash.refundMethods, [PaymentMethod.cash]);
    for (final method in [PaymentMethod.card, PaymentMethod.online]) {
      expect(method.refundMethods, [method, PaymentMethod.cash]);
    }
  });

  test('a reason for a refund is one short line', () {
    expect(normalizeRefundReason(' Cold soup '), 'Cold soup');
    expect(normalizeRefundReason('x' * maxRefundReasonLength), isNotNull);
    for (final bad in ['', ' ', 'a\nb', 'x' * (maxRefundReasonLength + 1)]) {
      expect(normalizeRefundReason(bad), isNull);
    }
  });

  test('names of an online payment status are checked', () {
    for (final status in OnlinePaymentStatus.values) {
      expect(OnlinePaymentStatus.fromName(status.name), status);
    }
    expect(() => OnlinePaymentStatus.fromName('lost'), throwsArgumentError);
  });
}
