import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../repositories/readable_notes.dart';
import 'assistant_controls.dart';

/// Lets the person choose which notes [reader] may get parts of.
class ReadableNotesPage extends StatelessWidget {
  /// Creates the page.
  const ReadableNotesPage({
    required this.notes,
    required this.reader,
    super.key,
  });

  /// The open notes.
  final ReadableNotes notes;

  /// Who gets the parts.
  final String reader;

  @override
  Widget build(BuildContext context) => RealmPage(
    topBar: const RealmTopBar(
      title: Text('Notes for cloud AI'),
      backKey: ValueKey('grimoire_ai_notes_back'),
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: StreamBuilder(
          stream: notes.changes,
          builder: (context, _) => _list(context),
        ),
      ),
    ),
  );

  Widget _list(BuildContext context) {
    final all = notes.notes;
    final open = {
      for (final note in all)
        if (!note.excludeFromCloudAi) note.id,
    };
    final closed = {
      for (final note in all)
        if (note.excludeFromCloudAi) note.id,
    };
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 16),
      itemCount: all.length + 1,
      itemBuilder: (context, index) {
        if (index > 0) {
          final note = all[index - 1];
          return assistantControl(
            'read_${note.id}',
            (key) => RealmSwitchTile(
              key: key,
              title: Text(note.title),
              value: open.contains(note.id),
              onChanged: (isAllowed) =>
                  notes.setCloudAi({note.id}, isAllowed: isAllowed),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 12,
            children: [
              Text(
                'When you ask something, parts of the notes that fit are sent '
                'to $reader, but only of those that are on here. This counts '
                'for every cloud AI, and on all your devices.',
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  '${open.length} of ${all.length} on',
                  key: const ValueKey('grimoire_ai_notes_count'),
                  style: context.texts.small,
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  assistantControl(
                    'read_all',
                    (key) => RealmButton.outline(
                      key: key,
                      onPressed: closed.isEmpty
                          ? null
                          : () => notes.setCloudAi(closed, isAllowed: true),
                      child: const Text('Turn all on'),
                    ),
                  ),
                  assistantControl(
                    'read_none',
                    (key) => RealmButton.outline(
                      key: key,
                      onPressed: open.isEmpty
                          ? null
                          : () => notes.setCloudAi(open, isAllowed: false),
                      child: const Text('Turn all off'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
