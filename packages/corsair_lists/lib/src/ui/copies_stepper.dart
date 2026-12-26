import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Makes a number of copies one lower or one higher.
class CopiesStepper extends StatelessWidget {
  /// Creates the control for [copies].
  const CopiesStepper({
    required this.name,
    required this.what,
    required this.copies,
    required this.onStep,
    super.key,
  });

  /// Tells this control from others, in keys and identifiers.
  final String name;

  /// What is counted, such as "copies to buy of Deckhand".
  final String what;

  /// The number now.
  final int copies;

  /// Gets 1 for one more, and -1 for one fewer.
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: .min,
    children: [
      Semantics(
        identifier: '${name}_less',
        child: RealmIconButton(
          key: ValueKey('${name}_less'),
          tooltip: 'Fewer $what',
          onPressed: copies > 0 ? () => onStep(-1) : null,
          icon: const Icon(RealmIcons.minusCircle),
        ),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 28),
        child: Text(
          '$copies',
          key: ValueKey('${name}_copies'),
          semanticsLabel: '$copies $what',
          textAlign: .center,
          style: context.texts.name,
        ),
      ),
      Semantics(
        identifier: '${name}_more',
        child: RealmIconButton(
          key: ValueKey('${name}_more'),
          tooltip: 'More $what',
          onPressed: copies < maxListedCopies ? () => onStep(1) : null,
          icon: const Icon(RealmIcons.plusCircle),
        ),
      ),
    ],
  );
}
