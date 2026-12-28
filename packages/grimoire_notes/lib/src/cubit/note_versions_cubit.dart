import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:meta/meta.dart';

/// What is known of the earlier versions of a note.
@immutable
sealed class const NoteVersionsState();

/// They are on their way.
final class const NoteVersionsLoading() extends NoteVersionsState;

/// They cannot be loaded now.
final class const NoteVersionsFailure(
  /// Why, for the person.
  final String message,
) extends NoteVersionsState;

/// They are here, and one of them may be open.
final class const NoteVersionsReady(
  /// The newest first.
  final List<NoteVersion> versions, {

  /// The one that the person looks at.
  final OpenVersion? open,
}) extends NoteVersionsState;

/// The version that the person looks at.
@immutable
sealed class const OpenVersion(
  /// Which one it is.
  final int revision,
);

/// Its text is on its way.
final class const VersionOpening(super.revision) extends OpenVersion;

/// Its text is here.
final class const VersionOpened(
  super.revision,

  /// What the note was.
  final NoteDocument note,
) extends OpenVersion;

/// Its text cannot be shown.
final class const VersionNotOpened(
  super.revision,

  /// Why, for the person.
  final String message,
) extends OpenVersion;

/// Loads the earlier versions of one note, and the text of one at a time.
class NoteVersionsCubit(final LocalVaultStore _store, final String _noteId)
    extends Cubit<NoteVersionsState> {
  this : super(const NoteVersionsLoading());

  int _loads = 0;

  /// Loads the list. Also after a [NoteVersionsFailure]. Only the answer to the
  /// last call counts.
  Future<void> load() async {
    final load = ++_loads;
    emit(const NoteVersionsLoading());
    NoteVersionsState next;
    try {
      next = NoteVersionsReady(await _store.listVersions(_noteId));
    } on Exception catch (error) {
      next = NoteVersionsFailure('$error');
    }
    if (!isClosed && load == _loads) {
      emit(next);
    }
  }

  /// Opens the version at [revision], or closes it if it is open. An answer for
  /// one that the person has left meanwhile is dropped.
  Future<void> toggle(int revision) async {
    final ready = state;
    if (ready is! NoteVersionsReady) {
      return;
    }
    if (ready.open?.revision == revision && ready.open is! VersionNotOpened) {
      emit(NoteVersionsReady(ready.versions));
      return;
    }
    final opening = VersionOpening(revision);
    emit(NoteVersionsReady(ready.versions, open: opening));
    OpenVersion opened;
    try {
      opened = switch (await _store.getVersion(_noteId, revision)) {
        final note? => VersionOpened(revision, note),
        null => VersionNotOpened(
          revision,
          'This version is not there any more, or cannot be read here.',
        ),
      };
    } on Exception catch (error) {
      opened = VersionNotOpened(revision, '$error');
    }
    if (state case NoteVersionsReady(:final open)
        when !isClosed && identical(open, opening)) {
      emit(NoteVersionsReady(ready.versions, open: opened));
    }
  }
}
