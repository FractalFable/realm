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
final class const FolderCardPictureStore(final Directory folder)
    implements CardPictureStore {
  static final _name = RegExp(
    r'^(.+)\.(png|jpe?g|webp|gif|bmp)$',
    caseSensitive: false,
  );

  /// Larger than any photo.
  static const _maxBytes = 100 * 1024 * 1024;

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
    return files;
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
    final file = (await _files())[number.toUpperCase()]?.first;
    if (file == null || file.$2.size > _maxBytes) return null;
    try {
      return await file.$1.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<bool> write(String number, Uint8List bytes) async {
    try {
      await folder.create(recursive: true);
      final old =
          (await _files())[number.toUpperCase()] ?? const <(File, FileStat)>[];
      final file = File('${folder.path}/$number.${_endingOf(bytes)}');
      // If the app or the power goes in the middle, the old one is still there.
      final next = File('${file.path}.new');
      await next.writeAsBytes(bytes, flush: true);
      await next.rename(file.path);
      for (final (other, _) in old) {
        if (other.uri.pathSegments.last.toLowerCase() !=
            file.uri.pathSegments.last.toLowerCase()) {
          await other.delete();
        }
      }
      return true;
    } on FileSystemException {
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
