import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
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
      (key) => RealmMenuButton<_Action>(
        key: key,
        tooltip: '${strings.actions}: ${checklist.name}',
        onSelected: (action) => switch (action) {
          .edit => editChecklist(context, checklist),
          .delete => _delete(context),
        },
        options: [
          for (final (action, icon, label) in [
            (_Action.edit, RealmIcons.edit, strings.edit),
            (_Action.delete, RealmIcons.delete, strings.delete),
          ])
            RealmOption(
              key: ValueKey('tavern_checklists_${action.name}'),
              value: action,
              identifier: 'tavern_checklists_${action.name}',
              icon: Icon(icon),
              child: Text(label),
            ),
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final strings = ChecklistsStrings.of(context);
    final toasts = RealmToasts.of(context);
    final cubit = context.read<ChecklistsCubit>();
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        key: const ValueKey('tavern_checklists_delete_dialog'),
        title: Text('${strings.delete}: ${checklist.name}'),
        content: Text(strings.deleteQuestion),
        actions: [
          checklistControl(
            'cancel_button',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          checklistControl(
            'confirm_button',
            (key) => RealmButton(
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
    if (error != null && !isRefusal(error)) {
      say(toasts, strings.explain(error));
    }
  }
}
