import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/checklists_cubit.dart';
import 'checklist_controls.dart';
import 'checklist_form.dart';
import 'checklists_strings.dart';

enum _Action { edit, delete }

/// What an admin can do with a checklist. Needs a [ChecklistsCubit] above it.
class ChecklistMenu extends StatelessWidget {
  /// Creates the menu of [checklist].
  const ChecklistMenu(this.checklist, {super.key});

  /// What to change.
  final ChecklistDto checklist;

  @override
  Widget build(BuildContext context) {
    final strings = ChecklistsStrings.of(context);
    return checklistControl(
      'menu_${checklist.name}',
      (key) => PopupMenuButton<_Action>(
        key: key,
        tooltip: '${strings.actions}: ${checklist.name}',
        onSelected: (action) => switch (action) {
          .edit => editChecklist(context, checklist),
          .delete => _delete(context),
        },
        itemBuilder: (_) => [
          for (final (action, icon, label) in [
            (_Action.edit, Icons.edit_outlined, strings.edit),
            (_Action.delete, Icons.delete_outlined, strings.delete),
          ])
            PopupMenuItem(
              key: ValueKey('tavern_checklists_${action.name}'),
              value: action,
              child: Semantics(
                identifier: 'tavern_checklists_${action.name}',
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(icon),
                    Flexible(child: Text(label)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final strings = ChecklistsStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<ChecklistsCubit>();
    final isSure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('tavern_checklists_delete_dialog'),
        scrollable: true,
        title: Text('${strings.delete}: ${checklist.name}'),
        content: Text(strings.deleteQuestion),
        actions: [
          checklistControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          checklistControl(
            'confirm_button',
            (key) => FilledButton(
              key: key,
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.delete),
            ),
          ),
        ],
      ),
    );
    if (!(isSure ?? false)) {
      return;
    }
    final error = (await cubit.delete(checklist.id)).errorOrNull;
    // The app checks who is signed in after a refusal, and these buttons go.
    if (error != null && !isRefusal(error) && messenger.mounted) {
      say(messenger, strings.explain(error));
    }
  }
}
