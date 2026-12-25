import 'package:material_ui/material_ui.dart';

import 'events_admin_strings.dart';

/// Builds a control whose key is also its identifier for tests and previews.
Widget eventsControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_events_admin_$id',
  child: build(ValueKey('tavern_events_admin_$id')),
);

/// Says [text] at the bottom of the screen, instead of what is there.
void say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Asks whether to delete what is called [name], after saying in [text] what
/// that does.
Future<bool> confirmDelete(
  BuildContext context, {
  required String name,
  required String text,
}) async {
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = EventsAdminStrings.of(context);
      return AlertDialog(
        key: const ValueKey('tavern_events_admin_delete_dialog'),
        scrollable: true,
        title: Text('${strings.delete}: $name'),
        content: Text(text),
        actions: [
          eventsControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          eventsControl(
            'confirm_button',
            (key) => FilledButton(
              key: key,
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.delete),
            ),
          ),
        ],
      );
    },
  );
  return isSure ?? false;
}
