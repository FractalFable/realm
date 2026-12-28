import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';

/// The tags of a note, and a button for more.
class NoteTags extends StatelessWidget {
  /// Creates the tags of [note].
  const NoteTags({
    required this.note,
    required this.allTags,
    required this.onShowTag,
    super.key,
  });

  /// Whose tags these are.
  final NoteDocument note;

  /// Every tag of the vault, to pick from.
  final List<String> allTags;

  /// Shows all notes with a tag.
  final ValueChanged<String> onShowTag;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: .center,
    spacing: 8,
    children: [
      for (final tag in note.tags.toList()..sort())
        Semantics(
          key: ValueKey(tag),
          identifier: 'grimoire_tag_$tag',
          child: Builder(
            builder: (context) => RealmChip.action(
              key: ValueKey('grimoire_tag_$tag'),
              onPressed: () => unawaited(_open(context, tag)),
              child: Text('#$tag'),
            ),
          ),
        ),
      Semantics(
        identifier: 'grimoire_add_tag',
        child: RealmChip.action(
          key: const ValueKey('grimoire_add_tag'),
          icon: const Icon(RealmIcons.add),
          onPressed: () => unawaited(_add(context)),
          child: const Text('Add tag'),
        ),
      ),
    ],
  );

  Future<void> _open(BuildContext context, String tag) async {
    final cubit = context.read<GrimoireWorkspaceCubit>();
    // Another note may be on the screen once the menu closes.
    final noteId = note.id;
    final choice = await showRealmMenu<bool>(
      context: context,
      options: const [
        RealmOption(
          value: true,
          identifier: 'grimoire_tag_show',
          key: ValueKey('grimoire_tag_show'),
          icon: Icon(RealmIcons.search),
          child: Text('Show notes with this tag'),
        ),
        RealmOption(
          value: false,
          identifier: 'grimoire_tag_remove',
          key: ValueKey('grimoire_tag_remove'),
          icon: Icon(RealmIcons.close),
          child: Text('Remove from this note'),
        ),
      ],
    );
    if (choice != null) {
      choice.value ? onShowTag(tag) : cubit.removeTag(noteId, tag);
    }
  }

  Future<void> _add(BuildContext context) async {
    final cubit = context.read<GrimoireWorkspaceCubit>();
    final has = {for (final tag in note.tags) tag.toLowerCase()};
    final text = await showRealmDialog<String>(
      context: context,
      canDismiss: false,
      builder: (_) => _TagDialog([
        for (final tag in allTags)
          if (!has.contains(tag.toLowerCase())) tag,
      ]),
    );
    if (text != null) {
      cubit.addTags(note.id, text);
    }
  }
}

class _TagDialog extends StatefulWidget {
  const _TagDialog(this.others);

  /// The tags of other notes.
  final List<String> others;

  @override
  State<_TagDialog> createState() => _TagDialogState();
}

class _TagDialogState extends State<_TagDialog> {
  /// More than this is faster to find by a letter.
  static const _shown = 12;

  String _text = '';

  void _submit() {
    if (GrimoireWorkspaceCubit.parseTags(_text).isNotEmpty) {
      Navigator.pop(context, _text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final typed = GrimoireWorkspaceCubit.parseTags(_text);
    // What is behind the last comma is not finished yet.
    final comma = _text.lastIndexOf(',') + 1;
    final start = _text
        .substring(comma)
        .replaceAll('#', '')
        .trim()
        .toLowerCase();
    final others = widget.others
        .where((tag) => tag.toLowerCase().contains(start))
        .take(_shown);
    return RealmDialog(
      title: const Text('Add tag'),
      fillsWidth: true,
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Semantics(
            identifier: 'grimoire_tag_field',
            child: RealmTextField(
              key: const ValueKey('grimoire_tag_field'),
              label: 'Tag',
              helper: 'Put a comma between several tags.',
              autofocus: true,
              textInputAction: .done,
              onChanged: (text) => setState(() => _text = text),
              onSubmitted: (_) => _submit(),
            ),
          ),
          if (others.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                for (final tag in others)
                  Semantics(
                    key: ValueKey(tag),
                    identifier: 'grimoire_tag_pick_$tag',
                    child: RealmChip.action(
                      key: ValueKey('grimoire_tag_pick_$tag'),
                      // Takes the place of its beginning.
                      onPressed: () => Navigator.pop(
                        context,
                        '${_text.substring(0, comma)}$tag',
                      ),
                      child: Text('#$tag'),
                    ),
                  ),
              ],
            ),
        ],
      ),
      actions: [
        RealmButton.quiet(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        Semantics(
          identifier: 'grimoire_tag_submit',
          child: RealmButton(
            key: const ValueKey('grimoire_tag_submit'),
            onPressed: typed.isEmpty ? null : _submit,
            child: const Text('Add'),
          ),
        ),
      ],
    );
  }
}
