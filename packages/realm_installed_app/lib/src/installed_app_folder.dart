import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'installed_app.dart';
import 'update_list.dart';

/// An [InstalledApp] in the folders that `apps/corsair/windows/launcher` makes.
class InstalledAppFolder implements InstalledApp {
  InstalledAppFolder._(
    this._root,
    this._own,
    this._program,
    this._updateKey,
    this._openHttp,
  );

  /// The app whose program is [executable], or `null` if no launcher installed
  /// it.
  static InstalledAppFolder? of(
    File executable, {
    required String program,
    required String updateKey,
    http.Client Function() openHttp = http.Client.new,
  }) {
    final own = executable.absolute.parent;
    final versions = own.parent;
    final app = InstalledAppFolder._(
      versions.parent,
      own,
      program,
      updateKey,
      openHttp,
    );
    return UpdateList.isVersion(_nameOf(own)) &&
            _nameOf(versions) == 'versions' &&
            app._launcher.existsSync()
        ? app
        : null;
  }

  final Directory _root;
  final Directory _own;
  final String _program;
  final String _updateKey;
  final http.Client Function() _openHttp;

  /// How often the launcher tries a version that shows nothing.
  static const _mostTries = 2;

  /// How long the server may send nothing.
  static const _patience = Duration(seconds: 30);

  /// Enough for all of it on a slow line.
  static const _longestUpdate = Duration(hours: 1);

  /// What gzip can add to a file that it cannot make smaller.
  static const _mostPacking = 1 << 16;

  /// The list of files is about a hundredth of this.
  static const _mostListBytes = 4 << 20;

  late final File _launcher = File(
    '${_root.path}/${_program[0].toUpperCase()}${_program.substring(1)}.exe',
  );

  static String _nameOf(FileSystemEntity entity) =>
      entity.uri.pathSegments.lastWhere((name) => name.isNotEmpty);

  @override
  late final Uri? server = _readServer();

  Uri? _readServer() {
    try {
      final text = File('${_root.path}/server.txt').readAsStringSync().trim();
      final address = Uri.tryParse(text);
      final isSafe =
          address != null &&
          address.host.isNotEmpty &&
          (address.isScheme('https') ||
              address.isScheme('http') &&
                  const {'localhost', '127.0.0.1'}.contains(address.host));
      return isSafe ? Uri.parse(address.origin) : null;
    } on FileSystemException {
      return null;
    }
  }

  Directory _folderOf(String version) =>
      Directory('${_root.path}/versions/$version');

  bool _hasProgram(Directory folder) =>
      File('${folder.path}/$_program.exe').existsSync();

  bool _works(Directory folder) =>
      File('${folder.path}/started.txt').existsSync();

  /// Whether the launcher does not start the version in [folder] any more.
  bool _hasFailed(Directory folder) {
    if (_works(folder)) return false;
    try {
      final tries = File('${folder.path}/tries.txt').readAsStringSync();
      return (int.tryParse(tries.trim()) ?? 0) >= _mostTries;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<void> hasStarted() async {
    try {
      File('${_own.path}/started.txt').writeAsStringSync('');
      await _cleanUp();
    } on FileSystemException {
      // Something else has a file open. The next start tries again.
    }
  }

  /// Keeps this version, the last one before it that worked, and newer ones.
  Future<void> _cleanUp() async {
    final number = UpdateList.numberOf(_nameOf(_own));
    int numberOf(Directory folder) => UpdateList.numberOf(_nameOf(folder));
    final older = [
      await for (final entity in Directory('${_root.path}/versions').list())
        if (entity is Directory &&
            UpdateList.isVersion(_nameOf(entity)) &&
            numberOf(entity) < number)
          entity,
    ]..sort((a, b) => numberOf(b).compareTo(numberOf(a)));
    final spare = older.where(_works).firstOrNull;
    for (final folder in older) {
      if (folder.path == spare?.path) continue;
      try {
        // Windows refuses if it still runs in another window. Deleting would
        // take only the files that it has not open.
        await (await folder.rename('${_root.path}/removing-${_nameOf(folder)}'))
            .delete(recursive: true);
      } on FileSystemException {
        // The next start tries again.
      }
    }
    // What an interrupted update, installation, or cleaning has left.
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    await for (final entity in _root.list()) {
      if (entity is! Directory ||
          !_isLeftOver.hasMatch(_nameOf(entity)) ||
          entity.statSync().modified.isAfter(yesterday)) {
        continue;
      }
      try {
        await entity.delete(recursive: true);
      } on FileSystemException {
        // The next start tries again.
      }
    }
  }

  static final _isLeftOver = RegExp(r'^(updating|installing|removing)-[-\w]+$');

  Future<bool>? _updating;

  /// Two at once would change each other's files, so they are one.
  @override
  Future<bool> update() =>
      _updating ??= _updateOnce().whenComplete(() => _updating = null);

  Future<bool> _updateOnce() async {
    final server = this.server;
    if (server == null || _updateKey.isEmpty) return false;
    final client = _openHttp();
    // Ends every download, also one that goes on and on.
    final deadline = Timer(_longestUpdate, client.close);
    try {
      return await _update(client, server);
    } finally {
      deadline.cancel();
      client.close();
    }
  }

  Future<bool> _update(http.Client client, Uri server) async {
    final text = await _getList(client, server.resolve('/windows/update.json'));
    if (text == null) return false;
    final list = await SignedUpdateList.read(text, _updateKey);
    if (list.program != _program || list.platform != UpdateList.windows) {
      throw const FormatException('This is an update for something else.');
    }
    // Never back to an old version, which can have a known mistake.
    if (UpdateList.numberOf(list.version) <=
        UpdateList.numberOf(_nameOf(_own))) {
      return false;
    }
    final target = _folderOf(list.version);
    if (_hasProgram(target)) return !_hasFailed(target);
    if (target.existsSync()) {
      // Something has deleted a part of it.
      await target.rename(
        '${_root.path}/removing-${list.version}-'
        '${DateTime.now().microsecondsSinceEpoch}',
      );
    }

    final work = Directory('${_root.path}/updating-$pid');
    try {
      if (work.existsSync()) await work.delete(recursive: true);
      for (final file in list.files) {
        final to = File('${work.path}/${file.path}');
        await to.parent.create(recursive: true);
        await _takeOwn(file, to) ||
            await _download(
              client,
              server.resolve('/windows/files/${file.hash}.gz'),
              file,
              to,
            );
      }
      await _rename(work, target);
    } finally {
      try {
        if (work.existsSync()) await work.delete(recursive: true);
      } on FileSystemException {
        // [_cleanUp] does it another day.
      }
    }
    return true;
  }

  /// `null` if the server has no Windows app.
  static Future<String?> _getList(http.Client client, Uri address) async {
    final response = await client
        .send(http.Request('GET', address))
        .timeout(_patience);
    final bytes = <int>[];
    await for (final part in response.stream.timeout(_patience)) {
      bytes.addAll(part);
      if (bytes.length > _mostListBytes) {
        throw const FormatException('The list of the update is too long.');
      }
    }
    return switch (response.statusCode) {
      200 => utf8.decode(bytes),
      404 => null,
      final status => throw HttpException('Status $status', uri: address),
    };
  }

  /// Most files stay the same from version to version. Returns whether this
  /// version has [file], which is then also in [to].
  Future<bool> _takeOwn(UpdateFile file, File to) async {
    final own = File('${_own.path}/${file.path}');
    if (!own.existsSync() || own.lengthSync() != file.size) return false;
    await _write(own.openRead(), to, file.size);
    // The copy counts, and not what it was made from.
    return await _hashOf(to.path) == file.hash;
  }

  static Future<bool> _download(
    http.Client client,
    Uri address,
    UpdateFile file,
    File to,
  ) async {
    final response = await client
        .send(http.Request('GET', address))
        .timeout(_patience);
    if (response.statusCode != 200) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      throw HttpException('Status ${response.statusCode}', uri: address);
    }
    var packed = 0;
    final parts = response.stream
        .timeout(_patience)
        .map((part) {
          packed += part.length;
          if (packed > file.size + _mostPacking) {
            throw const FormatException('A file of the update is too big.');
          }
          return part;
        })
        .transform(gzip.decoder);
    final size = await _write(parts, to, file.size);
    if (size != file.size || await _hashOf(to.path) != file.hash) {
      throw const FormatException('A file of the update is damaged.');
    }
    return true;
  }

  /// Writes [parts] to [to], also on the disk itself, so that a computer that
  /// loses its power does not keep a version with empty files. Stops soon after
  /// [most] bytes, because a few can be packed into far too many. Returns how
  /// many there were.
  static Future<int> _write(Stream<List<int>> parts, File to, int most) async {
    var size = 0;
    final opened = await to.open(mode: FileMode.write);
    try {
      await for (final part in parts) {
        size += part.length;
        if (size > most) break;
        await opened.writeFrom(part);
      }
      await opened.flush();
    } finally {
      await opened.close();
    }
    return size;
  }

  /// In a thread of its own, so that the app does not stop meanwhile.
  static Future<String> _hashOf(String path) => Isolate.run(
    () async => '${await sha256.bind(File(path).openRead()).first}',
  );

  /// Scanners for viruses open new files, and then Windows refuses for a moment.
  Future<void> _rename(Directory from, Directory to) async {
    for (var tries = 1; ; tries++) {
      try {
        await from.rename(to.path);
        return;
      } on FileSystemException {
        if (_hasProgram(to)) return; // Another window of the app was faster.
        if (tries == 10) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }

  @override
  Future<bool> startAgain() async {
    try {
      await Process.start(_launcher.path, [
        '--wait',
        '$pid',
      ], mode: ProcessStartMode.detached);
      return true;
    } on ProcessException {
      return false;
    }
  }
}
