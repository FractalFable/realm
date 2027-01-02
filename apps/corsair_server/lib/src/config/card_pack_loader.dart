import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:corsair_core/corsair_core.dart';

import 'corsair_server_config.dart';

/// The largest card pack that [loadCardPack] reads. Most of it is the bot.
const maxCardPackBytes = 128 * 1024 * 1024;

/// Reads the card pack at [CorsairServerConfig.cardPackUrl], or returns `null`
/// if none is set.
///
/// An address under `/branding/` of this server itself is read from
/// [brandingFolder], because the server cannot be asked before it has started.
/// Tries [attempts] times, because another machine may be slow or restarting.
///
/// Throws a [StateError] that says what is wrong. Starting without the pack
/// would break the decks and matches that use its cards.
Future<CardPackManifest?> loadCardPack(
  CorsairServerConfig config, {
  Directory? brandingFolder,
  int attempts = 3,
  Duration timeout = const Duration(minutes: 1),
  Duration pause = const Duration(seconds: 2),
}) async {
  final text = config.cardPackUrl;
  if (text == null) {
    return null;
  }
  final url = Uri.parse(text);
  final file = _ownFile(url, config.publicUrl, brandingFolder);
  final CardPackManifest pack;
  try {
    pack = CardPackManifest.parse(
      file == null
          ? await _download(url, attempts, timeout, pause)
          : await _collect(file.openRead()),
    );
    // Finds card IDs that are there twice, and starter decks that do not fit.
    buildDefaultCorsairCatalog(customPack: pack);
  } on HttpException catch (error) {
    throw _refused('could not be read: ${error.message}');
  } on IOException catch (error) {
    throw _refused(
      file == null
          ? 'could not be read (${error.runtimeType}). Is the address right, '
                'and can this server reach it?'
          : 'is not in the branding folder, or is not readable.',
    );
  } on TimeoutException {
    throw _refused('did not answer in time.');
  } on FormatException catch (error) {
    throw _refused('is not a card pack: ${error.message}');
    // CardCatalog.merge reports both as ArgumentError.
    // ignore: avoid_catching_errors
  } on ArgumentError catch (error) {
    throw _refused('cannot be used: ${error.message}');
  }
  return pack;
}

StateError _refused(String problem) =>
    StateError('The file at CORSAIR_CARD_PACK_URL $problem');

File? _ownFile(Uri url, Uri? publicUrl, Directory? folder) {
  if (publicUrl == null || folder == null || url.origin != publicUrl.origin) {
    return null;
  }
  return switch (url.pathSegments) {
    ['branding', ...final path]
        when path.isNotEmpty &&
            !path.any((part) => part == '..' || part.contains('/')) =>
      File([folder.path, ...path].join('/')),
    _ => null,
  };
}

Future<String> _download(
  Uri url,
  int attempts,
  Duration timeout,
  Duration pause,
) async {
  for (var attempt = 1; ; attempt++) {
    final client = HttpClient();
    try {
      return await _get(client, url).timeout(timeout);
    } on Exception catch (error) {
      if (error is FormatException || attempt >= attempts) {
        rethrow;
      }
    } finally {
      client.close(force: true);
    }
    await Future<void>.delayed(pause);
  }
}

Future<String> _get(HttpClient client, Uri url) async {
  final response = await (await client.getUrl(url)).close();
  if (response.statusCode != HttpStatus.ok) {
    throw HttpException('the answer has status ${response.statusCode}.');
  }
  return await _collect(response);
}

Future<String> _collect(Stream<List<int>> chunks) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in chunks) {
    bytes.add(chunk);
    if (bytes.length > maxCardPackBytes) {
      throw const FormatException(
        'it is larger than ${maxCardPackBytes ~/ (1024 * 1024)} MB.',
      );
    }
  }
  return utf8.decode(bytes.takeBytes());
}
