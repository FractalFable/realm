import 'package:material_ui/material_ui.dart';

/// Gives a control the same name for tests and for the browser.
Widget cashControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_cash_$id',
  child: build(ValueKey('tavern_cash_$id')),
);

/// A label with its amount at the other end of the line.
class AmountRow extends StatelessWidget {
  /// Creates the row. [id] is the end of the amount's key.
  const AmountRow(
    this.label,
    this.amount, {
    super.key,
    this.id,
    this.isStrong = false,
    this.isWrong = false,
  });

  /// What it is.
  final String label;

  /// How much it is.
  final String amount;

  /// The end of the amount's key, or `null` for none.
  final String? id;

  /// Whether it stands out.
  final bool isStrong;

  /// Whether somebody should look into it.
  final bool isWrong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontWeight: isStrong ? .bold : null,
      color: isWrong ? theme.colorScheme.error : null,
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            Expanded(child: Text(label, style: style)),
            Expanded(
              child: Text(
                amount,
                key: id == null ? null : ValueKey('tavern_cash_$id'),
                textAlign: .end,
                style: style,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows [text] at the bottom, instead of what was there.
void sayCashText(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));
