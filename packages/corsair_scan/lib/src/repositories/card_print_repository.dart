import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Gets the file at an address with what the server wants to know about the
/// player. Gives `null` if there is no such file.
typedef FetchFile = Future<Result<Uint8List?, ApiError>> Function(Uri url);

/// How the pictures of all cards look, to find them in other pictures.
abstract interface class CardPrintRepository {
  /// The prints of [catalog], or `null` if it comes without them.
  Future<Result<Uint8List?, ApiError>> printsOf(CardCatalog catalog);
}

/// Gets the prints from where the pictures of the cards are.
final class ServerCardPrints(final FetchFile _fetch)
    implements CardPrintRepository {
  /// The name of the file, beside the folders with the pictures.
  static const fileName = 'card-prints.bin';

  (Uri, Uint8List)? _last;

  @override
  Future<Result<Uint8List?, ApiError>> printsOf(CardCatalog catalog) async {
    final base = catalog.packs
        .map((pack) => pack.imageBaseUrl)
        .nonNulls
        .firstOrNull;
    if (base == null) return const Ok(null);
    final folder = base.path.endsWith('/')
        ? base
        : base.replace(path: '${base.path}/');
    // Another version of the cards has other pictures.
    final url = folder
        .resolve(fileName)
        .replace(queryParameters: {'v': catalog.manifest.version});
    if (_last case (final known, final prints) when known == url) {
      return Ok(prints);
    }
    final result = await _fetch(url);
    if (result case Ok(value: final prints?)) {
      // Such as a page that says that there is no such file.
      if (!CardPrints.canRead(prints)) return const Ok(null);
      _last = (url, prints);
    }
    return result;
  }
}

/// Prints in memory. For tests and previews.
final class FakeCardPrints implements CardPrintRepository {
  /// What [printsOf] gives.
  Result<Uint8List?, ApiError> prints = const Ok(null);

  @override
  Future<Result<Uint8List?, ApiError>> printsOf(CardCatalog catalog) async =>
      prints;
}
