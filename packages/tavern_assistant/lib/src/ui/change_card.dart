import 'package:material_ui/material_ui.dart';

import '../cubit/conversation.dart';
import 'assistant_strings.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget assistantControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_assistant_$id',
  child: build(ValueKey('tavern_assistant_$id')),
);

/// A change that the assistant suggests, for the person to confirm.
class ChangeCard extends StatelessWidget {
  /// Creates a card. Its buttons are named after [id].
  const ChangeCard({
    required this.id,
    required this.change,
    required this.onConfirm,
    required this.onDismiss,
    super.key,
  });

  /// Tells it from the other cards.
  final String id;

  /// What would change, and how far that is.
  final SuggestedChange change;

  /// Called when the person wants the change.
  final VoidCallback onConfirm;

  /// Called when the person does not want it.
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final strings = AssistantStrings.of(context);
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final outcome = strings.outcome(change);
    final isBad = switch (change.status) {
      .failed || .unclear || .held => true,
      _ => false,
    };
    return Card.outlined(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 8,
          children: [
            Text(
              strings.describe(change.proposal),
              style: textTheme.titleMedium,
            ),
            if (outcome != null)
              Semantics(
                liveRegion: true,
                child: Row(
                  spacing: 8,
                  children: [
                    if (change.status == .done)
                      Icon(
                        Icons.check_circle_outlined,
                        color: colorScheme.primary,
                      ),
                    Flexible(
                      child: Text(
                        outcome,
                        style: isBad
                            ? TextStyle(color: colorScheme.error)
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            if (change.canConfirm)
              Wrap(
                spacing: 8,
                children: [
                  assistantControl(
                    'confirm_$id',
                    (key) => FilledButton(
                      key: key,
                      onPressed: onConfirm,
                      child: Text(
                        change.status == .failed
                            ? strings.retry
                            : strings.confirm,
                      ),
                    ),
                  ),
                  assistantControl(
                    'dismiss_$id',
                    (key) => TextButton(
                      key: key,
                      onPressed: onDismiss,
                      child: Text(strings.dismiss),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
