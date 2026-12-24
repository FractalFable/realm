import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// The curve that Web Push uses for everything: P-256.
final p256 = ECCurve_secp256r1();

/// How many bytes [encodePoint] returns.
const pointLength = 65;

/// Makes a random private key.
ECPrivateKey newPrivateKey() {
  final random = Random.secure();
  while (true) {
    final key = privateKeyFrom([
      for (var i = 0; i < 32; i++) random.nextInt(256),
    ]);
    if (key != null) {
      return key;
    }
  }
}

/// The private key in these 32 [bytes], or `null` if they are not one.
ECPrivateKey? privateKeyFrom(List<int> bytes) {
  final number = _toInt(bytes);
  return bytes.length != 32 || number == BigInt.zero || number >= p256.n
      ? null
      : ECPrivateKey(number, p256);
}

/// The public key that belongs to [key].
ECPoint publicPointOf(ECPrivateKey key) => (p256.G * key.d)!;

/// Writes [point] as a browser does: a 4, then x, then y.
Uint8List encodePoint(ECPoint point) => point.getEncoded(false);

/// Reads what [encodePoint] writes, or returns `null`.
///
/// The library takes any two numbers. With a point that is not on the curve, an
/// attacker could learn about our private key.
ECPoint? decodePoint(List<int> bytes) {
  if (bytes.length != pointLength || bytes.first != 4) {
    return null;
  }
  final curve = p256.curve;
  final x = _toInt(bytes.sublist(1, 33));
  final y = _toInt(bytes.sublist(33));
  if (x >= _prime || y >= _prime) {
    return null;
  }
  final a = curve.a!.toBigInteger()!;
  final b = curve.b!.toBigInteger()!;
  final isOnCurve = (y * y - (x * x * x + a * x + b)) % _prime == BigInt.zero;
  return isOnCurve ? curve.createPoint(x, y) : null;
}

/// Writes [number] as exactly 32 bytes.
Uint8List to32Bytes(BigInt number) {
  final bytes = Uint8List(32);
  var rest = number;
  for (var i = 31; i >= 0; i--) {
    bytes[i] = (rest & _lastByte).toInt();
    rest >>= 8;
  }
  return bytes;
}

/// The numbers of the curve go from 0 up to this one.
final _prime = BigInt.parse(
  'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
  radix: 16,
);

final _lastByte = BigInt.from(0xff);

BigInt _toInt(List<int> bytes) =>
    bytes.fold(BigInt.zero, (sum, byte) => (sum << 8) | BigInt.from(byte));
