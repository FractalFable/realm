import 'package:grimoire_core/grimoire_core.dart';

/// The open notes, as far as the assistant has to do with them.
abstract interface class ReadableNotes {
  /// All notes as they are now, also those that no cloud AI may read.
  List<NoteDocument> get notes;

  /// Says when [notes] has changed.
  Stream<void> get changes;

  /// Lets cloud AI read the notes in [ids], or no longer.
  void setCloudAi(Set<String> ids, {required bool isAllowed});
}
