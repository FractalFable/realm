import 'money.dart';

/// How many happy hours a venue can have.
const maxHappyHours = 20;

/// Whether something can cost [percent] less.
bool isPercentOff(int percent) => percent >= 1 && percent <= 100;

/// What [price] is with [percentOff], to the nearest smallest coin. A half goes
/// up, so nobody gets more off than they were told.
Money priceWithPercentOff(Money price, int percentOff) => Money(
  minorUnits: (price.minorUnits * (100 - percentOff) + 50) ~/ 100,
  currencyCode: price.currencyCode,
);
