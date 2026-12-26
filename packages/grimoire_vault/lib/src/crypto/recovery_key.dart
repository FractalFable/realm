import 'dart:typed_data';

/// Letters and digits that nobody mixes up on paper (Crockford's Base32).
const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// How many random bytes a recovery key has: 160 bits, which nobody can guess.
const recoveryKeyLength = 20;

/// Writes a recovery key as 8 groups of 4 characters.
String formatRecoveryKey(List<int> bytes) {
  final text = StringBuffer();
  var bits = 0;
  var count = 0;
  for (final byte in bytes) {
    bits = bits << 8 | byte;
    count += 8;
    while (count >= 5) {
      count -= 5;
      text.write(_alphabet[bits >> count & 31]);
      bits &= (1 << count) - 1;
    }
  }
  return [for (var i = 0; i < text.length; i += 4) '$text'.substring(i, i + 4)]
      .join('-');
}

/// Reads what the person typed, or returns `null` if that cannot be a recovery
/// key. Spaces, dashes, and lower case do not matter.
Uint8List? parseRecoveryKey(String input) {
  final text = input
      .toUpperCase()
      .replaceAll(RegExp(r'[\s\-–—]'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');
  if (text.length != recoveryKeyLength * 8 ~/ 5) {
    return null;
  }
  final bytes = BytesBuilder();
  var bits = 0;
  var count = 0;
  for (final character in text.split('')) {
    final value = _alphabet.indexOf(character);
    if (value < 0) {
      return null;
    }
    bits = bits << 5 | value;
    count += 5;
    if (count >= 8) {
      count -= 8;
      bytes.addByte(bits >> count);
      bits &= (1 << count) - 1;
    }
  }
  return bytes.takeBytes();
}
