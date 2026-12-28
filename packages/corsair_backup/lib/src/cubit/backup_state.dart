import 'package:meta/meta.dart';
import 'package:realm_client/realm_client.dart';

import '../repositories/backup_file.dart';

/// What the player sees of saving and restoring.
@immutable
sealed class BackupState {
  const BackupState();
}

/// Looks at what is on this device, or brings something back.
final class BackupBusy extends BackupState {
  /// Creates a [BackupBusy].
  const BackupBusy({this.isRestoring = false});

  /// Whether it brings something back.
  final bool isRestoring;
}

/// Offers to save and to restore.
final class BackupReady extends BackupState {
  /// Creates a [BackupReady].
  const BackupReady({
    required this.contents,
    required this.found,
    this.savedAs,
    this.saveProblem,
    this.openProblem,
  });

  /// What is on this device, a few words for each part.
  final List<String> contents;

  /// Backups in the downloads, if the player cannot choose a file.
  final List<TextFile> found;

  /// The name of the file that was just saved.
  final String? savedAs;

  /// Why nothing was saved.
  final String? saveProblem;

  /// Why the chosen file cannot be restored.
  final String? openProblem;
}

/// Shows what is in the chosen [file], and asks whether to restore it.
final class BackupChosen extends BackupState {
  /// Creates a [BackupChosen].
  const BackupChosen({required this.file, required this.contents});

  /// The backup.
  final BackupFile file;

  /// What is in it, a few words for each part.
  final List<String> contents;
}

/// It is done.
final class BackupRestored extends BackupState {
  /// Creates a [BackupRestored].
  const BackupRestored(this.news);

  /// What came back and what did not, a sentence each.
  final List<String> news;
}
