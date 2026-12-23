import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKeyData;
import 'package:cryptography/dart.dart' show DartArgon2id;
import 'package:meta/meta.dart';

/// Hashes passwords with Argon2id, in the usual `$argon2id$v=19$...` text form.
///
/// One hash takes about 0.2 seconds of one core and 19 MiB. It runs in its own
/// isolate, so other requests carry on. Limit how many run at once.
class const PasswordHasher() {
  /// The cost set by the security audit of 2026-12-22, which is one of OWASP's
  /// recommended settings. After a change here, [needsRehash] is true for older
  /// hashes, and they keep working.
  static const _current = _Cost(memoryKiB: 19456, iterations: 2, lanes: 1);
  static const _saltLength = 16;
  static const _hashLength = 32;

  /// Hashes [password] with a new random salt.
  Future<String> hash(String password) async {
    final random = Random.secure();
    final salt = Uint8List.fromList(
      List.generate(_saltLength, (_) => random.nextInt(256)),
    );
    final hash = await _derive(password, salt, _current, _hashLength);
    return '\$argon2id\$v=19\$$_current\$${_encode(salt)}\$${_encode(hash)}';
  }

  /// Whether [password] belongs to the [stored] hash.
  ///
  /// Without one, it takes as long and returns `false`, so the time does not
  /// tell whether an account exists. Throws a [StateError] if [stored] is not
  /// in the expected form.
  Future<bool> verify(String password, String? stored) async {
    if (stored == null) {
      await _derive(password, Uint8List(_saltLength), _current, _hashLength);
      return false;
    }
    final parsed = _Stored.parse(stored);
    final hash = await _derive(
      password,
      parsed.salt,
      parsed.cost,
      parsed.hash.length,
    );
    return _equal(hash, parsed.hash);
  }

  /// Whether [stored] was made with another cost than new hashes are. Replace
  /// it at the next sign-in, when the password is known.
  bool needsRehash(String stored) => _Stored.parse(stored).cost != _current;
}

Future<Uint8List> _derive(
  String password,
  Uint8List salt,
  _Cost cost,
  int length,
) => Isolate.run(() async {
  final argon2id = DartArgon2id(
    memory: cost.memoryKiB,
    iterations: cost.iterations,
    parallelism: cost.lanes,
    hashLength: length,
    // With its own isolates, the package can crash the server when one is slow
    // (dint-dev/cryptography issue 177), and it uses far more memory.
    maxIsolates: 0,
  );
  final key = await argon2id.deriveKey(
    secretKey: SecretKeyData(utf8.encode(password)),
    nonce: salt,
  );
  return Uint8List.fromList(await key.extractBytes());
});

/// Compares every byte, so the time does not tell where the first difference is.
bool _equal(Uint8List a, Uint8List b) {
  var difference = a.length ^ b.length;
  for (var i = 0; i < min(a.length, b.length); i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

String _encode(List<int> bytes) => base64.encode(bytes).replaceAll('=', '');

Uint8List _decode(String text) => base64.decode(base64.normalize(text));

@immutable
class const _Cost({
  required final int memoryKiB,
  required final int iterations,
  required final int lanes,
}) {
  @override
  bool operator ==(Object other) =>
      other is _Cost &&
      other.memoryKiB == memoryKiB &&
      other.iterations == iterations &&
      other.lanes == lanes;

  @override
  int get hashCode => Object.hash(memoryKiB, iterations, lanes);

  @override
  String toString() => 'm=$memoryKiB,t=$iterations,p=$lanes';
}

class _Stored._(final _Cost cost, final Uint8List salt, final Uint8List hash) {
  factory _Stored.parse(String text) {
    final match = _form.firstMatch(text);
    try {
      if (match != null) {
        return _Stored._(
          _Cost(
            memoryKiB: int.parse(match[1]!),
            iterations: int.parse(match[2]!),
            lanes: int.parse(match[3]!),
          ),
          _decode(match[4]!),
          _decode(match[5]!),
        );
      }
    } on FormatException {
      // Its message repeats the text, which should not end up in a log.
    }
    throw StateError('A stored password hash is not in the Argon2id form.');
  }

  static final _form = RegExp(
    r'^\$argon2id\$v=19\$m=(\d{1,7}),t=(\d{1,3}),p=(\d{1,2})'
    r'\$([A-Za-z0-9+/]{11,86})\$([A-Za-z0-9+/]{22,86})$',
  );
}
