import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:meta/meta.dart';

/// One file of a version.
@immutable
class const UpdateFile({
  /// Where it is in the folder of the version, with `/` between the names.
  required final String path,
  required final int size,

  /// The SHA-256 of what is in it, in hexadecimal digits. The server has it
  /// packed with gzip, under this name.
  required final String hash,
}) {
  /// Throws a [FormatException] for anything that does not belong into a folder
  /// of its own.
  factory UpdateFile.fromJson(Object? json) => switch (json) {
    {
      'path': final String path,
      'size': final int size,
      'hash': final String hash,
    }
        when _isSafe(path) &&
            size >= 0 &&
            RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) =>
      UpdateFile(path: path, size: size, hash: hash),
    _ => throw FormatException('This is no file of an update.', '$json'),
  };

  /// Encodes this file to JSON.
  Map<String, Object?> toJson() => {'path': path, 'size': size, 'hash': hash};

  /// No other folder, no other drive, and none of the names that Windows keeps
  /// for devices or would change.
  static bool _isSafe(String path) =>
      path.length <= 200 &&
      path
          .split('/')
          .every(
            (name) =>
                RegExp(r'^[A-Za-z0-9_\-+@ .]+$').hasMatch(name) &&
                !name.startsWith(' ') &&
                !name.endsWith('.') &&
                !name.endsWith(' ') &&
                !RegExp(
                  r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
                  caseSensitive: false,
                ).hasMatch(name),
          );
}

/// All files of a version of a [program].
@immutable
class UpdateList {
  /// Creates the list of [files].
  UpdateList({
    required this.program,
    required this.platform,
    required this.version,
    required List<UpdateFile> files,
  }) : files = List.unmodifiable(files) {
    if (!isVersion(version)) {
      throw FormatException('This is no version.', version);
    }
    if (files.fold(0, (sum, file) => sum + file.size) > mostBytes) {
      throw const FormatException('This version is too big.');
    }
    final paths = {for (final file in files) file.path.toLowerCase()};
    if (paths.length != files.length ||
        platform == windows && !paths.contains('$program.exe')) {
      throw const FormatException('This version is not complete.');
    }
  }

  /// Throws a [FormatException] if anything is wrong with [json].
  factory UpdateList.fromJson(Object? json) => switch (json) {
    {
      'program': final String program,
      'platform': final String platform,
      'version': final String version,
      'files': final List<Object?> files,
    } =>
      UpdateList(
        program: program,
        platform: platform,
        version: version,
        files: [for (final file in files) UpdateFile.fromJson(file)],
      ),
    _ => throw const FormatException('This is no list of an update.'),
  };

  /// More than an app has, so that a broken list cannot fill the disk.
  static const mostBytes = 500 << 20;

  /// Which app this is, so that one cannot become another.
  final String program;

  /// Which computers it is for, such as [windows].
  final String platform;

  /// Windows on 64-bit processors of Intel and AMD.
  static const windows = 'windows-x64';

  /// See [isVersion].
  final String version;
  final List<UpdateFile> files;

  /// Whether [text] is a number, which is higher for a newer version, and a word
  /// to tell versions apart, such as `20261231184500-1a2b3c4d5e6f`. It is also
  /// the name of a folder. The launcher checks the same.
  static bool isVersion(String text) =>
      RegExp(r'^\d{1,18}-[a-z0-9]{1,60}$').hasMatch(text);

  /// The number in a [version].
  static int numberOf(String version) => int.parse(version.split('-').first);

  /// Encodes this list to JSON.
  Map<String, Object?> toJson() => {
    'program': program,
    'platform': platform,
    'version': version,
    'files': [for (final file in files) file.toJson()],
  };
}

/// An [UpdateList] with a signature. Only whoever has the secret key can make
/// one that the app accepts, and not whoever gets into the server.
abstract final class SignedUpdateList {
  static final _ed25519 = DartEd25519();

  /// So that a signature for something else never counts here.
  static List<int> _signed(String list) =>
      utf8.encode('realm_installed_app update 1\n$list');

  /// The key for [read] that belongs to [secretKey], 64 hexadecimal digits.
  static Future<String> publicKeyOf(String secretKey) async {
    final pair = await _ed25519.newKeyPairFromSeed(_fromHex(secretKey));
    return _toHex((await pair.extractPublicKey()).bytes);
  }

  /// Signs [list].
  static Future<String> write(UpdateList list, String secretKey) async {
    final text = jsonEncode(list.toJson());
    final signature = await _ed25519.sign(
      _signed(text),
      keyPair: await _ed25519.newKeyPairFromSeed(_fromHex(secretKey)),
    );
    // The text itself is signed, so nobody has to write it in the same way.
    return jsonEncode({'list': text, 'signature': _toHex(signature.bytes)});
  }

  /// Reads what [write] made. Throws a [FormatException] if it is damaged, or
  /// not signed with the secret key that belongs to [publicKey].
  static Future<UpdateList> read(String text, String publicKey) async {
    if (jsonDecode(text) case {
      'list': final String list,
      'signature': final String signature,
    }) {
      final isGenuine = await _ed25519.verify(
        _signed(list),
        signature: Signature(
          _fromHex(signature, bytes: 64),
          publicKey: SimplePublicKey(
            _fromHex(publicKey),
            type: KeyPairType.ed25519,
          ),
        ),
      );
      if (isGenuine) return UpdateList.fromJson(jsonDecode(list));
    }
    throw const FormatException('This update has no valid signature.');
  }

  static List<int> _fromHex(String text, {int bytes = 32}) {
    if (text.length != bytes * 2 || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) {
      // Without the text, which can be the secret key.
      throw FormatException('This is no key or signature of $bytes bytes.');
    }
    return [
      for (var i = 0; i < text.length; i += 2)
        int.parse(text.substring(i, i + 2), radix: 16),
    ];
  }

  static String _toHex(List<int> bytes) =>
      [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join();
}
