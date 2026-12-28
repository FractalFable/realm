import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';

/// Saves a file on the device. Returns whether it could.
typedef SaveExport = bool Function({
  required String name,
  required Uint8List bytes,
  required String type,
});

/// Says what an export is, and that nothing protects it, and then saves it.
///
/// Needs a [GrimoireWorkspaceCubit] above [context].
Future<void> askToExport(BuildContext context, SaveExport saveFile) async {
  final cubit = context.read<GrimoireWorkspaceCubit>();
  final toasts = RealmToasts.of(context);
  final state = cubit.state;
  if (state is! GrimoireWorkspaceReady) {
    return;
  }
  final isSure = await showRealmDialog<bool>(
    context: context,
    builder: (context) => RealmDialog(
      title: const Text('Export all notes'),
      content: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        spacing: 12,
        children: [
          const Text(
            'You get one ZIP file. In it, each note is a Markdown file that '
            'other apps can open. Notes in the trash and earlier versions are '
            'not in it.',
          ),
          const Text(
            'The file is not encrypted. Whoever gets it can read your notes.',
          ),
          if (state.unreadableCount case final count when count > 0)
            Text(
              '${count == 1 ? 'One note' : '$count notes'} cannot be read here, '
              'and will be missing.',
            ),
          if (state.isOffline)
            const Text(
              'There is no connection, so newer changes from other devices '
              'will be missing.',
            ),
        ],
      ),
      actions: [
        RealmButton.quiet(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        Semantics(
          identifier: 'grimoire_export_confirm',
          child: RealmButton(
            key: const ValueKey('grimoire_export_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save the file'),
          ),
        ),
      ],
    ),
  );
  // The vault may have been locked meanwhile.
  if (!(isSure ?? false) || !context.mounted) {
    return;
  }
  final file = cubit.exportAll();
  if (file == null) {
    return;
  }
  final isSaved = saveFile(
    name: file.name,
    bytes: file.bytes,
    type: 'application/zip',
  );
  toasts.show(
    isSaved
        ? 'Saved as ${file.name}.'
        : 'The file could not be saved on this device.',
  );
}
