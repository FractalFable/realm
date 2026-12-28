import 'dart:async';

import 'package:grimoire_assistant/grimoire_assistant.dart';
import 'package:grimoire_core/grimoire_core.dart';

NoteDocument note(
  String id,
  String title,
  String text, {
  bool isClosed = true,
}) => NoteDocument(
  id: id,
  title: title,
  createdAt: DateTime.utc(2026, 12),
  updatedAt: DateTime.utc(2026, 12, 3, 12),
  excludeFromCloudAi: isClosed,
  blocks: [RichTextBlock(id: 'b1', text: text)],
);

final garden = note('garden', 'Garden', 'Plant the tomatoes in May.');
final doctor = note('doctor', 'Doctor', 'The tomatoes give me a rash.');
final trip = note('trip', 'Trip', 'The train to Trieste leaves at noon.');

final local = AiChoice(
  AiAccess(
    provider: .thisDevice,
    server: Uri(scheme: 'http', host: 'localhost', port: 11434, path: '/v1'),
  ),
  'example-model',
);
const cloud = AiChoice(
  AiAccess(provider: .openAi, key: 'sk-example'),
  'example-model',
);

class TestNotes(List<NoteDocument> first) implements ReadableNotes {
  @override
  List<NoteDocument> notes = first;

  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  void setCloudAi(Set<String> ids, {required bool isAllowed}) {
    notes = [
      for (final note in notes)
        if (ids.contains(note.id))
          note.copyWith(excludeFromCloudAi: !isAllowed)
        else
          note,
    ];
    _changes.add(null);
  }
}
