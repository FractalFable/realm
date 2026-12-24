import 'money.dart';
import 'one_line.dart';

/// Whose payments a cash report covers.
enum CashReportScope {
  /// What one person took, who has the money on them.
  own,

  /// What everyone took, because they share one drawer.
  everyone;

  /// Parses a [CashReportScope] from its [name].
  static CashReportScope fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'scope', 'Unknown CashReportScope.'));
}

/// The most characters that the note on a cash report can have.
const maxCashReportNoteLength = 200;

/// [input] as it is stored on a cash report, or `null` if it is too long, looks
/// blank, or has characters that could make it look like another text.
String? normalizeCashReportNote(String input) =>
    normalizeLine(input, maxLength: maxCashReportNoteLength);

/// The notes and coins of a currency in minor units, the biggest first, or
/// nothing if this app does not know them. People then type the total.
List<int> cashPieces(String currencyCode) => switch (currencyCode) {
  'EUR' => const [
    ...[50000, 20000, 10000, 5000, 2000, 1000, 500],
    ...[200, 100, 50, 20, 10, 5, 2, 1],
  ],
  _ => const [],
};

/// Whether [money] can be in a drawer: nothing or more, and few enough digits
/// to stay exact in a browser, also when a few such amounts are added up.
bool isCashAmount(Money money) =>
    money.minorUnits >= 0 && money.minorUnits <= 100000000000000;
