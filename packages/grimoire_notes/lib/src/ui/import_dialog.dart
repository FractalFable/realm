import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';
import '../cubit/note_import_cubit.dart';

export '../cubit/note_import_cubit.dart' show PickImport;

/// Lets the person choose files, shows what is in them, and adds the notes.
///
/// Needs a [GrimoireWorkspaceCubit] above [context].
Future<void> askToImport(
  BuildContext context,
  PickImport pick, {
  required bool canPickFolder,
  required bool asksAboutAi,
}) async {
  final notes = context.read<GrimoireWorkspaceCubit>();
  final cubit = NoteImportCubit(notes, pick);
  await showRealmDialog<void>(
    context: context,
    // A stray tap would lose what was read.
    canDismiss: false,
    builder: (_) => _ImportDialog(
      notes: notes,
      cubit: cubit,
      canPickFolder: canPickFolder,
      asksAboutAi: asksAboutAi,
    ),
  );
  await cubit.close();
}

String _count(int count, String one, String many) =>
    count == 1 ? 'One $one' : '$count $many';

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({
    required this.notes,
    required this.cubit,
    required this.canPickFolder,
    required this.asksAboutAi,
  });

  final GrimoireWorkspaceCubit notes;
  final NoteImportCubit cubit;
  final bool canPickFolder;
  final bool asksAboutAi;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  bool _mayAiRead = false;
  late final StreamSubscription<void> _whileOpen;

  @override
  void initState() {
    super.initState();
    // Once the vault is locked, nobody may see what was in the files.
    _whileOpen = widget.notes.stream.listen(
      null,
      onDone: () {
        if (mounted) {
          Navigator.of(context).removeRoute(ModalRoute.of(context)!);
        }
      },
    );
  }

  @override
  void dispose() {
    unawaited(_whileOpen.cancel());
    super.dispose();
  }

  void _choose({required bool isFolder}) => unawaited(
    widget.cubit.choose(isFolder: isFolder, excludeFromCloudAi: !_mayAiRead),
  );

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<NoteImportCubit, NoteImportState>(
        bloc: widget.cubit,
        builder: (context, state) {
          final isOffline = switch (widget.notes.state) {
            GrimoireWorkspaceReady(:final isOffline) => isOffline,
            _ => true,
          };
          return PopScope(
            canPop: state is! ImportAdding,
            child: RealmDialog(
              key: const ValueKey('grimoire_import_dialog'),
              title: const Text('Import notes'),
              content: Semantics(
                liveRegion: state is! ImportAdding,
                child: Column(
                  crossAxisAlignment: .stretch,
                  mainAxisSize: .min,
                  spacing: 12,
                  children: switch (state) {
                    ImportChoosing() when isOffline => const [
                      Text(
                        'There is no connection. You can import notes once it '
                        'is back.',
                      ),
                    ],
                    ImportChoosing() => _choosing(),
                    ImportReading() => const [
                      Text('Reading the files…'),
                      RealmProgressBar(semanticsLabel: 'Reading the files'),
                    ],
                    ImportRead(:final found, :final fits) => _read(found, fits),
                    ImportAdding(:final done, :final total) => [
                      Text('$done of $total notes are saved.'),
                      RealmProgressBar(
                        value: done / total,
                        semanticsLabel: 'Saving the notes',
                      ),
                      const Text('Keep this page open until all are.'),
                    ],
                    ImportDone(:final total, :final waiting) => [
                      Text(
                        '${_count(total, 'note is', 'notes are')} in your '
                        'vault now.',
                      ),
                      if (waiting > 0)
                        Text(
                          '${_count(waiting, 'of them is', 'of them are')} not '
                          'on the server yet. Keep this page open until your '
                          'notes say "Saved".',
                        ),
                    ],
                  },
                ),
              ),
              actions: _actions(state, isOffline: isOffline),
            ),
          );
        },
      );

  static Widget _button(String name, String text, VoidCallback onPressed) =>
      Semantics(
        identifier: 'grimoire_import_$name',
        child: RealmButton(
          key: ValueKey('grimoire_import_$name'),
          onPressed: onPressed,
          child: Text(text),
        ),
      );

  List<Widget> _choosing() => [
    const Text(
      'Choose Markdown files, such as those of Obsidian, or an export of this '
      'app. They can also be in a ZIP file.',
    ),
    if (widget.asksAboutAi)
      Semantics(
        identifier: 'grimoire_import_cloud_ai',
        child: RealmSwitchTile(
          key: const ValueKey('grimoire_import_cloud_ai'),
          padding: EdgeInsets.zero,
          title: const Text('Cloud AI may read these notes'),
          subtitle: const Text(
            'Notes of an export keep what you chose for them.',
          ),
          value: _mayAiRead,
          onChanged: (value) => setState(() => _mayAiRead = value),
        ),
      ),
    // Above the rest, so that a phone held sideways shows them too. Below the
    // dialog, three buttons would leave it no room.
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _button('files', 'Choose files', () => _choose(isFolder: false)),
        if (widget.canPickFolder)
          _button('folder', 'Choose a folder', () => _choose(isFolder: true)),
      ],
    ),
    const Text(
      'Links between the notes and their tags come along. Pictures do not.',
    ),
    const Text(
      'The new notes are encrypted like all others. The files stay where they '
      'are, and are not encrypted.',
    ),
  ];

  /// More would be a list that nobody reads.
  static const _mostProblems = 20;

  List<Widget> _read(NoteImport found, bool fits) => [
    Text(
      found.notes.isEmpty
          ? 'There is no new note in there.'
          : '${_count(found.notes.length, 'new note', 'new notes')} found.',
      style: context.texts.name,
    ),
    if (!fits)
      Text(
        'That is too much. A vault can have $maxNotes notes, and yours has room '
        'for ${widget.notes.room < 0 ? 0 : widget.notes.room} more.',
      ),
    if (found.alreadyHere case final count when count > 0)
      Text(
        '${_count(count, 'note is', 'notes are')} here already, with the same '
        'text, and will not be added again.',
      ),
    if (found.otherFiles case final count when count > 0)
      Text(
        '${_count(count, 'other file is', 'other files are')} left out, such as '
        'pictures and hidden notes.',
      ),
    for (final (:name, :problem) in found.problems.take(_mostProblems))
      Text(switch (problem) {
        .unreadable => '"$name" could not be read.',
        .tooLong => '"$name" is too long.',
        .newerExport => '"$name" is from a newer version of this app.',
        .changedAfterExport =>
          '"$name" was changed after the export. You get the note as it was '
              'exported. For the new text, import this file alone.',
      }),
    if (found.problems.length - _mostProblems case final more when more > 0)
      Text('And $more more like these.'),
  ];

  List<Widget> _actions(NoteImportState state, {required bool isOffline}) {
    Widget close(String text) => Semantics(
      identifier: 'grimoire_import_close',
      child: RealmButton.quiet(
        key: const ValueKey('grimoire_import_close'),
        onPressed: () => Navigator.pop(context),
        child: Text(text),
      ),
    );
    return switch (state) {
      ImportChoosing() => [close(isOffline ? 'Close' : 'Cancel')],
      ImportReading() => [close('Cancel')],
      ImportRead(:final found, :final fits) => [
        close(found.notes.isEmpty || !fits ? 'Close' : 'Cancel'),
        if (found.notes.isNotEmpty && fits)
          _button(
            'add',
            found.notes.length == 1
                ? 'Add the note'
                : 'Add ${found.notes.length} notes',
            () => unawaited(widget.cubit.add()),
          ),
      ],
      ImportAdding() => const [],
      ImportDone() => [close('Close')],
    };
  }
}
