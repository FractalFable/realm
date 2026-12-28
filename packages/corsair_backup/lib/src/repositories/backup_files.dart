import 'package:realm_client/realm_client.dart';

import 'backup_file.dart';

/// Where backups go to and come from.
abstract interface class BackupFiles {
  /// Saves [text] as [name] in the downloads. Returns whether it worked.
  bool save({required String name, required String text});

  /// Whether [pick] works here. If not, there is [find].
  bool get canPick;

  /// Asks the player for a file, or gives `null` if they choose none.
  Future<TextFile?> pick();

  /// The newest backups in the downloads.
  List<TextFile> find();
}

/// The files of this device.
final class const DeviceBackupFiles() implements BackupFiles {
  @override
  bool save({required String name, required String text}) =>
      saveTextFile(name: name, text: text, type: 'application/json');

  @override
  bool get canPick => canPickTextFile;

  @override
  Future<TextFile?> pick() => pickTextFile(accept: '.json,application/json');

  @override
  List<TextFile> find() =>
      findDownloads(start: BackupFile.nameStart, end: BackupFile.nameEnd);
}

/// Files in memory. For tests and previews.
final class FakeBackupFiles({@override final bool canPick = true})
    implements BackupFiles {
  /// What is in the downloads.
  final List<TextFile> files = [];

  /// Whether [save] works.
  bool canSave = true;

  /// What [pick] gives.
  TextFile? picked;

  @override
  bool save({required String name, required String text}) {
    if (canSave) {
      files.insert(0, TextFile(name: name, text: text));
    }
    return canSave;
  }

  @override
  Future<TextFile?> pick() async => picked;

  @override
  List<TextFile> find() => [...files];
}
