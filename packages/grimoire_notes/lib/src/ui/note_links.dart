import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';
import 'note_list.dart';

/// A link to another note. It has the name of that note, also after a new one.
class NoteLinkCard extends StatelessWidget {
  /// Creates the card.
  const NoteLinkCard({
    required this.block,
    required this.title,
    required this.isInTrash,
    required this.onOpen,
    super.key,
  });

  /// The link.
  final NoteLinkBlock block;

  /// The title of the linked note, or `null` if that is not here.
  final String? title;

  /// Whether the linked note is in the trash, from where it can come back.
  final bool isInTrash;

  /// Opens the linked note.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => RealmCard(
    child: Semantics(
      identifier: 'grimoire_link_${block.id}',
      child: RealmTile(
        key: ValueKey('grimoire_link_${block.id}'),
        leading: Icon(
          title == null || isInTrash ? RealmIcons.warning : RealmIcons.link,
        ),
        title: Text(block.alias ?? title ?? 'Missing note'),
        subtitle: Text(
          title == null
              ? 'It was deleted, or cannot be read here.'
              : isInTrash
              ? 'In the trash'
              : 'Linked note',
        ),
        onPressed: title == null || isInTrash ? null : onOpen,
      ),
    ),
  );
}

/// Asks for a note, and appends a link to it to the note [noteId].
Future<void> addNoteLink(BuildContext context, String noteId) async {
  final cubit = context.read<GrimoireWorkspaceCubit>();
  if (cubit.state case GrimoireWorkspaceReady(:final notes)) {
    final targetId = await showRealmDialog<String>(
      context: context,
      builder: (_) => _LinkDialog([
        for (final note in notes)
          if (note.id != noteId) note,
      ]),
    );
    if (targetId != null) {
      cubit.addLink(noteId, targetId: targetId);
    }
  }
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog(this.notes);

  final List<NoteDocument> notes;

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  /// More than this is faster to find by a word.
  static const _shown = 20;

  String _query = '';

  @override
  Widget build(BuildContext context) {
    final hits = const LocalNoteSearchIndex().search(
      notes: widget.notes,
      query: _query,
      graphDepth: 0,
      requireAllTerms: true,
    );
    return RealmDialog(
      title: const Text('Link to a note'),
      fillsWidth: true,
      content: widget.notes.isEmpty
          ? const Text('There is no other note yet.')
          : Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                Semantics(
                  identifier: 'grimoire_link_search',
                  child: RealmTextField(
                    key: const ValueKey('grimoire_link_search'),
                    label: 'Search notes',
                    prefix: const Icon(RealmIcons.search),
                    autofocus: true,
                    autocorrect: false,
                    textInputAction: .search,
                    onChanged: (query) => setState(() => _query = query),
                  ),
                ),
                if (hits.isEmpty)
                  Semantics(
                    liveRegion: true,
                    child: const Text('No notes match.'),
                  ),
                for (final hit in hits.take(_shown))
                  Semantics(
                    key: ValueKey(hit.note.id),
                    identifier: 'grimoire_link_to_${hit.note.id}',
                    child: RealmTile(
                      key: ValueKey('grimoire_link_to_${hit.note.id}'),
                      leading: const Icon(RealmIcons.notePencil),
                      title: NoteList.titleOf(hit.note.title, hit),
                      subtitle: NoteList.subtitleOf(hit),
                      onPressed: () => Navigator.pop(context, hit.note.id),
                    ),
                  ),
                if (hits.length > _shown)
                  Text(
                    '${hits.length - _shown} more. Search to find them.',
                    style: context.texts.small,
                  ),
              ],
            ),
      actions: [
        RealmButton.quiet(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
