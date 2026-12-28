import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';
import 'note_reader.dart';
import 'saving_status.dart';

/// The deleted notes. The person can read them, take them back, or delete them
/// for good.
///
/// It is a part of the page and no dialog, so that locking the vault closes it.
class TrashView extends StatefulWidget {
  /// Creates a view of the trash in [state].
  const TrashView({required this.state, super.key});

  /// Has the notes in the trash.
  final GrimoireWorkspaceReady state;

  @override
  State<TrashView> createState() => _TrashViewState();
}

class _TrashViewState extends State<TrashView> {
  /// The note that is open.
  String? _openId;

  /// Whether notes are being deleted for good.
  bool _isDeleting = false;

  /// Deletes only what the person has seen here, and not what another device
  /// puts in the trash meanwhile.
  Future<void> _deleteForGood(List<NoteDocument> notes) async {
    final cubit = context.read<GrimoireWorkspaceCubit>();
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        title: Text(
          notes.length == 1
              ? 'Delete this note for good?'
              : 'Delete ${notes.length} notes for good?',
        ),
        content: Text(
          notes.length == 1
              ? '"${notes.single.title}" cannot come back after this.'
              : 'They cannot come back after this.',
        ),
        actions: [
          RealmButton.quiet(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          Semantics(
            identifier: 'grimoire_delete_for_good_confirm',
            child: RealmButton.danger(
              key: const ValueKey('grimoire_delete_for_good_confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete for good'),
            ),
          ),
        ],
      ),
    );
    if (!(isSure ?? false) || !mounted) {
      return;
    }
    setState(() => _isDeleting = true);
    await cubit.deleteForGood(notes.map((note) => note.id));
    if (mounted) {
      setState(() => _isDeleting = false);
    }
  }

  void _restore(NoteDocument note) {
    final cubit = context.read<GrimoireWorkspaceCubit>();
    final toasts = RealmToasts.of(context);
    if (cubit.isDeleting(note.id)) {
      toasts.show('This note is being deleted for good.');
      return;
    }
    unawaited(cubit.restoreNote(note.id));
    toasts.show('"${note.title}" is back in your notes.');
  }

  @override
  Widget build(BuildContext context) {
    final notes = widget.state.trash;
    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text('Trash', style: context.texts.heading),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SavingStatus(widget.state.saving),
        ),
        Text(
          notes.isEmpty
              ? 'The trash is empty.'
              : 'Deleted notes stay here until you delete them for good.',
        ),
        if (notes.isNotEmpty) ...[
          RealmCard(
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [for (final note in notes) _row(note)],
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              identifier: 'grimoire_empty_trash',
              child: RealmButton.danger(
                key: const ValueKey('grimoire_empty_trash'),
                onPressed: _isDeleting
                    ? null
                    : () => unawaited(_deleteForGood(notes)),
                child: const Text('Empty the trash'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(NoteDocument note) {
    final isOpen = note.id == _openId;
    return Column(
      key: ValueKey('grimoire_trashed_row_${note.id}'),
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          identifier: 'grimoire_trashed_row',
          expanded: isOpen,
          child: RealmTile(
            key: ValueKey('grimoire_trashed_${note.id}'),
            leading: const Icon(RealmIcons.notePencil),
            title: Text(note.title),
            subtitle: Text('Deleted ${note.deletedAt!.toLocal().englishShort}'),
            trailing: Icon(
              isOpen ? RealmIcons.chevronDown : RealmIcons.chevronRight,
            ),
            onPressed: () => setState(() => _openId = isOpen ? null : note.id),
          ),
        ),
        if (isOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                NoteReader(note: note),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Semantics(
                      identifier: 'grimoire_restore_note',
                      child: RealmButton(
                        key: const ValueKey('grimoire_restore_note'),
                        icon: const Icon(RealmIcons.arrowCounterClockwise),
                        onPressed: _isDeleting ? null : () => _restore(note),
                        child: const Text('Restore'),
                      ),
                    ),
                    Semantics(
                      identifier: 'grimoire_delete_for_good',
                      child: RealmButton.quiet(
                        key: const ValueKey('grimoire_delete_for_good'),
                        icon: const Icon(RealmIcons.delete),
                        onPressed: _isDeleting
                            ? null
                            : () => unawaited(_deleteForGood([note])),
                        child: const Text('Delete for good'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
