import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

import 'menu_admin_strings.dart';

/// Shows [text] for a moment.
void say(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Waits for [change], and says so if it failed. The app itself deals with
/// errors about the session.
Future<void> tell(BuildContext context, Future<ApiResult<void>> change) async {
  final strings = MenuAdminStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  if ((await change).errorOrNull case final error?
      when error.code != .unauthorized && error.code != .forbidden) {
    say(messenger, strings.explain(error));
  }
}

/// What an admin can do with an entry on the menu.
enum MenuAction {
  /// Adds an item to a category.
  addItem(Icons.add),

  /// Opens the form of the entry.
  edit(Icons.edit_outlined),

  /// Moves the entry towards the start.
  up(Icons.arrow_upward),

  /// Moves the entry towards the end.
  down(Icons.arrow_downward),

  /// Deletes the entry, after a question.
  delete(Icons.delete_outlined);

  const MenuAction(this.icon);

  /// Stands next to its label.
  final IconData icon;
}

/// On while something is on sale. It shows the new position at once, and jumps
/// back if the server says no.
class AvailabilitySwitch extends StatefulWidget {
  /// Creates a switch for the item or the option [id].
  const AvailabilitySwitch({
    required this.id,
    required this.label,
    required this.isAvailable,
    required this.send,
    super.key,
  });

  /// What it is about, which also ends the key and the identifier.
  final String id;

  /// What a screen reader says.
  final String label;

  /// What the server said last.
  final bool isAvailable;

  /// Tells the server.
  final Future<ApiResult<void>> Function(String id, {required bool isAvailable})
  send;

  @override
  State<AvailabilitySwitch> createState() => _AvailabilitySwitchState();
}

class _AvailabilitySwitchState extends State<AvailabilitySwitch> {
  bool? _wanted;

  Future<void> _set(bool value) async {
    if (_wanted != null) {
      return; // One at a time, so that the last answer is about the last tap.
    }
    setState(() => _wanted = value);
    await tell(context, widget.send(widget.id, isAvailable: value));
    if (mounted) {
      setState(() => _wanted = null);
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_menu_admin_available_${widget.id}',
    label: widget.label,
    child: Switch(
      key: ValueKey('tavern_menu_admin_available_${widget.id}'),
      value: _wanted ?? widget.isAvailable,
      onChanged: (value) => unawaited(_set(value)),
    ),
  );
}

/// The button that shows what an admin can do with an entry.
class ActionMenu extends StatelessWidget {
  /// Creates the button for the entry [name].
  const ActionMenu({
    required this.id,
    required this.name,
    required this.actions,
    required this.onSelected,
    super.key,
  });

  /// Ends the key and the identifier.
  final String id;

  /// Which entry it is about.
  final String name;

  /// What can be done now, with labels.
  final Map<MenuAction, String> actions;

  /// Called with what the admin wants.
  final ValueChanged<MenuAction> onSelected;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_menu_admin_$id',
    child: PopupMenuButton<MenuAction>(
      key: ValueKey('tavern_menu_admin_$id'),
      tooltip: '${MenuAdminStrings.of(context).actions}: $name',
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final MapEntry(key: action, value: label) in actions.entries)
          PopupMenuItem(
            key: ValueKey('tavern_menu_admin_${action.name}'),
            value: action,
            child: Semantics(
              identifier: 'tavern_menu_admin_${action.name}',
              child: Row(
                spacing: 12,
                children: [
                  Icon(action.icon),
                  Flexible(child: Text(label)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
