import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../repositories/backup_file.dart';
import '../repositories/backup_files.dart';
import '../repositories/backup_part.dart';
import 'backup_state.dart';

/// Saves all [parts] to a file, and restores them from one.
class BackupCubit extends Cubit<BackupState> {
  /// Creates a [BackupCubit]. It calls [onRestored] after a restore, also if it
  /// was closed meanwhile, so that the app shows what is new.
  BackupCubit({
    required this.parts,
    required this.files,
    required this.onRestored,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       super(const BackupBusy());

  /// What a backup has, in the order in which the player sees it.
  final List<BackupPart> parts;

  /// Where backups are.
  final BackupFiles files;

  /// Called after a restore.
  final VoidCallback onRestored;

  final DateTime Function() _clock;

  /// Looks at what is on this device.
  Future<void> load() => _showDevice();

  Future<void> _showDevice({
    String? savedAs,
    String? saveProblem,
    String? openProblem,
  }) async {
    final (:json, :problem) = await _read();
    _emit(
      BackupReady(
        contents: _describe(json),
        found: files.canPick ? const [] : files.find(),
        savedAs: savedAs,
        saveProblem: saveProblem ?? problem,
        openProblem: openProblem,
      ),
    );
  }

  Future<({Map<String, Object> json, String? problem})> _read() async {
    final json = <String, Object>{};
    String? problem;
    for (final part in parts) {
      switch (await part.backUp()) {
        case Ok(:final value):
          if (value != null) {
            json[part.name] = value;
          }
        case Err(:final error):
          problem ??= error;
      }
    }
    return (json: json, problem: problem);
  }

  List<String> _describe(Map<String, Object> json) => [
    for (final part in parts)
      if (json[part.name] case final json?)
        ?_try(() => part.describe(json), orElse: '${part.label}: damaged'),
  ];

  /// Files come from anywhere, so a part can have anything in it.
  static T _try<T>(T Function() run, {required T orElse}) {
    try {
      return run();
      // Whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return orElse;
    }
  }

  void _emit(BackupState state) {
    if (!isClosed) {
      emit(state);
    }
  }

  /// Saves everything to a new file, or nothing if a part cannot be read.
  Future<void> save() async {
    if (state is! BackupReady) {
      return;
    }
    emit(const BackupBusy());
    final (:json, :problem) = await _read();
    if (problem != null) {
      await _showDevice(saveProblem: 'Nothing was saved. $problem');
      return;
    }
    final file = BackupFile(savedAt: _clock(), parts: json);
    final isSaved = files.save(name: file.name, text: file.encode());
    await _showDevice(
      savedAs: isSaved ? file.name : null,
      saveProblem: isSaved ? null : 'The file could not be saved here.',
    );
  }

  /// Lets the player choose a file.
  Future<void> pick() async {
    if (state is! BackupReady) {
      return;
    }
    // The window for files is in front of the page meanwhile. Some browsers
    // never say that it was closed, so the page stays as it is.
    if (await files.pick() case final file?) {
      await open(file);
    }
  }

  /// Shows what is in [file].
  Future<void> open(TextFile file) async {
    // The dialog can be gone before a file is chosen or read.
    if (isClosed || state is! BackupReady) {
      return;
    }
    switch (BackupFile.decode(file.text)) {
      case Ok(:final value):
        final contents = _describe(value.parts);
        final names = {for (final part in parts) part.name};
        if (!names.containsAll(value.parts.keys)) {
          contents.add('Something that this version of the app does not know');
        }
        emit(BackupChosen(file: value, contents: contents));
      case Err(:final error):
        await _showDevice(openProblem: error);
    }
  }

  /// Goes back from the chosen file, or from the end of a restore.
  Future<void> back() async {
    if (state case BackupChosen() || BackupRestored()) {
      emit(const BackupBusy());
      await _showDevice();
    }
  }

  /// Adds what is in the chosen file and not on this device.
  Future<void> restore() async {
    if (state case BackupChosen(:final file)) {
      emit(const BackupBusy(isRestoring: true));
      final news = <String>[];
      for (final part in parts) {
        if (file.parts[part.name] case final json?) {
          try {
            news.addAll(await part.restore(json));
            // See [_try].
            // ignore: avoid_catches_without_on_clauses
          } catch (_) {
            news.add('${part.label}: this part of the backup is damaged.');
          }
        }
      }
      onRestored();
      _emit(BackupRestored(news));
    }
  }
}
