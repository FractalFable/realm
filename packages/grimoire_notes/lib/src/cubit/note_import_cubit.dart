import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:meta/meta.dart';

import 'grimoire_workspace_cubit.dart';

/// Asks the person for files, or for a folder with everything in it. Gives none
/// if they change their mind.
typedef PickImport = Future<List<ImportFile>> Function({
  required bool isFolder,
});

/// How far an import is.
@immutable
sealed class const NoteImportState();

/// The person has to choose files.
final class const ImportChoosing() extends NoteImportState;

/// The files are being read.
final class const ImportReading() extends NoteImportState;

/// The files are read, and nothing is saved.
final class const ImportRead(
  /// What is in them.
  final NoteImport found, {

  /// Whether the vault has room for all of it.
  required final bool fits,
}) extends NoteImportState;

/// The notes are being saved.
final class const ImportAdding(
  /// How many are done.
  final int done,

  /// How many there are.
  final int total,
) extends NoteImportState;

/// The notes are in the vault.
final class const ImportDone(
  /// How many there are.
  final int total, {

  /// How many of them the server does not have yet.
  required final int waiting,
}) extends NoteImportState;

/// One import of files into the notes of a [GrimoireWorkspaceCubit].
class NoteImportCubit(
  final GrimoireWorkspaceCubit _notes,
  final PickImport _pick,
) extends Cubit<NoteImportState> {
  this : super(const ImportChoosing());

  int _asked = 0;

  /// Asks for files, and reads them. Also after another choice.
  Future<void> choose({
    required bool isFolder,
    required bool excludeFromCloudAi,
  }) async {
    if (state is ImportReading || state is ImportAdding) {
      return;
    }
    // Some browsers never say that the person has changed their mind.
    final asked = ++_asked;
    final files = await _pick(isFolder: isFolder);
    if (isClosed || asked != _asked || files.isEmpty) {
      return;
    }
    emit(const ImportReading());
    // Many files take a moment, so let the screen say so first.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (isClosed) {
      return;
    }
    final found = _notes.readFiles(
      files,
      excludeFromCloudAi: excludeFromCloudAi,
    );
    emit(ImportRead(found, fits: found.notes.length <= _notes.room));
  }

  /// Saves what was found.
  Future<void> add() async {
    if (state case ImportRead(:final found, fits: true)
        when found.notes.isNotEmpty) {
      _asked++;
      final total = found.notes.length;
      emit(ImportAdding(0, total));
      final waiting = await _notes.addNotes(
        found.notes,
        onSaved: (done) {
          if (!isClosed) {
            emit(ImportAdding(done, total));
          }
        },
      );
      if (!isClosed) {
        emit(ImportDone(total, waiting: waiting));
      }
    }
  }
}
