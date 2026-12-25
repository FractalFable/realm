import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';

/// Version prefix for compact base64url Corsair deck share codes.
const String deckShareCodePrefix = 'CSR1.';

final _versionedPrefixPattern = RegExp(r'^CSR\d+\.');
final _base64UrlPattern = RegExp(r'^[A-Za-z0-9_-]+={0,2}$');

/// Returns `true` when [input] begins with a versioned `CSR<n>.` prefix.
bool looksLikeDeckShareCode(String input) =>
    _versionedPrefixPattern.hasMatch(input.trim());

/// Encodes [deck] into a versioned share code (`CSR1.<base64url>`).
///
/// The payload is the UTF-8 canonical `<count>x<cardId>` decklist from
/// [formatDeckListText], encoded as unpadded base64url.
String encodeDeckShareCode(DeckList deck) {
  final bytes = utf8.encode(formatDeckListText(deck));
  final encoded = base64UrlEncode(bytes).replaceAll('=', '');
  return '$deckShareCodePrefix$encoded';
}

/// Decodes a `CSR1.<base64url>` share code back into `<count>x<cardId>` text.
///
/// Throws [FormatException] with a user-facing message for wrong versions,
/// empty payloads, or malformed base64url / UTF-8 data.
String decodeDeckShareCode(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) {
    throw const FormatException('Share code must not be empty.');
  }
  if (!trimmed.startsWith(deckShareCodePrefix)) {
    final versionMatch = _versionedPrefixPattern.firstMatch(trimmed);
    if (versionMatch != null) {
      throw FormatException(
        'Unsupported deck share code version "${versionMatch.group(0)}". '
        'Expected "$deckShareCodePrefix".',
      );
    }
    throw const FormatException(
      'Invalid deck share code: must start with "$deckShareCodePrefix".',
    );
  }
  final payload = trimmed
      .substring(deckShareCodePrefix.length)
      .replaceAll(RegExp(r'\s+'), '');
  if (payload.isEmpty) {
    throw const FormatException('Invalid deck share code: payload is empty.');
  }
  if (!_base64UrlPattern.hasMatch(payload)) {
    throw const FormatException(
      'Invalid deck share code: payload contains non-base64url characters.',
    );
  }
  try {
    final normalized = base64Url.normalize(payload);
    final decoded = utf8.decode(base64Url.decode(normalized));
    if (decoded.trim().isEmpty) {
      throw const FormatException(
        'Invalid deck share code: decoded decklist is empty.',
      );
    }
    return decoded;
  } on FormatException catch (error) {
    if (error.message.startsWith('Invalid deck share code:')) {
      rethrow;
    }
    throw const FormatException(
      'Invalid deck share code: malformed base64url or UTF-8 payload.',
    );
  }
}
