import 'dart:io';
import 'dart:typed_data';

import 'card_picture_store.dart';

/// The pictures of [app] on this device: a folder of the person who uses this
/// Windows computer or this Mac. On other systems, only in memory.
CardPictureStore openCardPictureStore(String app) =>
    switch (Platform.environment) {
      {'APPDATA': final folder} when Platform.isWindows =>
        FolderCardPictureStore(Directory('$folder\\Realm\\$app-card-pictures')),
      {'HOME': final home} when Platform.isMacOS => FolderCardPictureStore(
        Directory('$home/Library/Application Support/Realm/$app-card-pictures'),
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

  /// How often the app has changed something, so that a list from before that is
  /// not taken for a new one.
  int _changes = 0;

  /// The change that comes last. The next one waits for it, or two for the same
  /// card would not know about each other's file.
  Future<void> _last = Future.value();

  Future<T> _change<T>(Future<T> Function() change) {
    final result = _last.then((_) => change()).whenComplete(() {
      _changes++;
      _known = const {};
    });
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// The files for each card, the newest first.
  Future<Map<String, List<(File, FileStat)>>> _files() async {
    final changes = _changes;
    final files = <String, List<(File, FileStat)>>{};
    try {
      await for (final entry in folder.list()) {
        final name = _name.firstMatch(entry.uri.pathSegments.last)?[1];
        if (entry is! File || name == null) continue;
        if (!cardNumberPattern.hasMatch(name)) continue;
        // A person can write the number in small letters.
        final stat = entry.statSync();
        if (stat.type == .notFound) continue; // It is gone since then.
        (files[name.toUpperCase()] ??= []).add((entry, stat));
      }
    } on FileSystemException {
      // There is no folder yet, or it belongs to somebody else.
    }
    for (final same in files.values) {
      same.sort((a, b) => b.$2.modified.compareTo(a.$2.modified));
    }
    if (changes == _changes) _known = files;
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
  Future<bool> write(String number, Uint8List bytes) =>
      _change(() => _write(number, bytes));

  Future<bool> _write(String number, Uint8List bytes) async {
    // Anything else could be a way out of the folder.
    if (!cardNumberPattern.hasMatch(number)) return false;
    // One that was never finished is written over the next time.
    final next = File('${folder.path}/$number.new');
    try {
      await folder.create(recursive: true);
      final old = await _filesOf(number);
      final file = File('${folder.path}/$number.${_endingOf(bytes)}');
      // If the app or the power goes in the middle, the old one is still there.
      await next.writeAsBytes(bytes, flush: true);
      await next.rename(file.path);
      for (final other in old) {
        // Windows takes small and large letters for the same.
        if (_nameOf(other) != _nameOf(file)) await _delete(other);
      }
      return true;
    } on FileSystemException {
      await _delete(next);
      return false;
    }
  }

  @override
  Future<void> remove(String number) =>
      _change(() async => await (await _filesOf(number)).map(_delete).wait);

  Future<List<File>> _filesOf(String number) async => [
    ...?(await _files())[number.toUpperCase()]?.map((same) => same.$1),
  ];

  static String _nameOf(File file) => file.uri.pathSegments.last.toLowerCase();

  static Future<void> _delete(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // It is gone, or another program holds it, and it stays.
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
  Future<void> Function()? get openFolder {
    final program = switch (Platform.operatingSystem) {
      'windows' => 'explorer.exe',
      'macos' => 'open',
      _ => null,
    };
    if (program == null) return null;
    return () async {
      try {
        await folder.create(recursive: true);
        await Process.start(program, [folder.path]);
      } on IOException {
        // The page says where it is.
      }
    };
  }
}
