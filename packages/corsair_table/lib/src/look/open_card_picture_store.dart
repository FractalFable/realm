import 'dart:io';
import 'dart:typed_data';

import 'card_picture_store.dart';

/// The pictures of [app] on this device: a folder of the person who uses this
/// Windows computer. On other systems, only in memory.
CardPictureStore openCardPictureStore(String app) =>
    switch (Platform.environment['APPDATA']) {
      final folder? when Platform.isWindows => FolderCardPictureStore(
        Directory('$folder\\Realm\\$app-card-pictures'),
      ),
      _ => MemoryCardPictureStore(),
    };

/// Keeps each picture as a file in [folder], with the number of the card as its
/// name. The player can put files there, too.
final class FolderCardPictureStore(final Directory folder)
    implements CardPictureStore {
  static final _name = RegExp(
    r'^(.+)\.(png|jpe?g|webp|gif|bmp)$',
    caseSensitive: false,
  );

  /// Larger than any photo.
  static const _maxBytes = 100 * 1024 * 1024;

  /// What was in the folder the last time. Looking again for each picture would
  /// be slow with many of them.
  Map<String, List<(File, FileStat)>> _known = const {};

  int _writes = 0;

  /// The files for each card, the newest first.
  Future<Map<String, List<(File, FileStat)>>> _files() async {
    final files = <String, List<(File, FileStat)>>{};
    try {
      await for (final entry in folder.list()) {
        final name = _name.firstMatch(entry.uri.pathSegments.last)?[1];
        if (entry is! File || name == null) continue;
        if (!cardNumberPattern.hasMatch(name)) continue;
        // A person can write the number in small letters.
        (files[name.toUpperCase()] ??= []).add((entry, entry.statSync()));
      }
    } on FileSystemException {
      // There is no folder yet, or it belongs to somebody else.
    }
    for (final same in files.values) {
      same.sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    }
    return _known = files;
  }

  @override
  Future<Map<String, int>> list() async => {
    for (final MapEntry(key: number, value: files) in (await _files()).entries)
      number: Object.hash(
        files.first.$1.path,
        files.first.$2.modified,
        files.first.$2.size,
      ),
  };

  @override
  Future<Uint8List?> read(String number) async {
    final key = number.toUpperCase();
    final file = (_known[key] ?? (await _files())[key])?.first.$1;
    if (file == null) return null;
    try {
      if (await file.length() > _maxBytes) return null;
      return await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<bool> write(String number, Uint8List bytes) async {
    // Anything else could be a way out of the folder.
    if (!cardNumberPattern.hasMatch(number)) return false;
    // Another one for the same card can be on its way.
    final next = File('${folder.path}/$number.${_writes++}.new');
    try {
      await folder.create(recursive: true);
      final old =
          (await _files())[number.toUpperCase()] ?? const <(File, FileStat)>[];
      final file = File('${folder.path}/$number.${_endingOf(bytes)}');
      // If the app or the power goes in the middle, the old one is still there.
      await next.writeAsBytes(bytes, flush: true);
      await next.rename(file.path);
      for (final (other, _) in old) {
        if (other.uri.pathSegments.last.toLowerCase() !=
            file.uri.pathSegments.last.toLowerCase()) {
          await other.delete();
        }
      }
      _known = const {};
      return true;
    } on FileSystemException {
      try {
        await next.delete();
      } on FileSystemException {
        // It was not there yet, or is the picture by now.
      }
      return false;
    }
  }

  @override
  Future<void> remove(String number) async {
    final files =
        (await _files())[number.toUpperCase()] ?? const <(File, FileStat)>[];
    for (final (file, _) in files) {
      try {
        await file.delete();
      } on FileSystemException {
        // Another program holds it, and it stays.
      }
    }
    _known = const {};
  }

  /// What the name of a picture with [bytes] ends with.
  static String _endingOf(Uint8List bytes) => switch (bytes) {
    [0xFF, 0xD8, ...] => 'jpg',
    [0x47, 0x49, 0x46, ...] => 'gif',
    [0x42, 0x4D, ...] => 'bmp',
    [0x52, 0x49, 0x46, 0x46, ...] => 'webp',
    _ => 'png',
  };

  @override
  Future<void> Function()? get openFolder => Platform.isWindows
      ? () async {
          try {
            await folder.create(recursive: true);
            await Process.start('explorer.exe', [folder.path]);
          } on IOException {
            // The page says where it is.
          }
        }
      : null;
}
