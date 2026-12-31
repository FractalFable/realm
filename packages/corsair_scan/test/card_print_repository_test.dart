import 'dart:convert';
import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_scan/corsair_scan.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// A file with the prints of [count] cards.
Uint8List file(int count) => CardPrints([
  for (var i = 0; i < count; i++) ('TST-$i', Int8List(printLength)),
]).toBytes();

void main() {
  CardCatalog catalog({String? pictures, String version = '1.0.0'}) =>
      CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'test',
          name: 'Test',
          version: version,
          imageBaseUrl: pictures == null ? null : Uri.parse(pictures),
          cards: buildDefaultCorsairCatalog().manifest.cards,
        ),
      );

  test('gets the file beside the pictures, once for each version', () async {
    final asked = <String>[];
    final prints = ServerCardPrints((url) async {
      asked.add('$url');
      return Ok(file(asked.length));
    });
    for (final (cards, count) in [
      (catalog(pictures: 'https://example.com/cards/'), 1),
      (catalog(pictures: 'https://example.com/cards'), 1),
      (catalog(pictures: 'https://example.com/cards', version: '2.0.0'), 2),
    ]) {
      expect((await prints.printsOf(cards)).valueOrNull, file(count));
    }
    expect(asked, [
      'https://example.com/cards/card-prints.bin?v=1.0.0',
      'https://example.com/cards/card-prints.bin?v=2.0.0',
    ]);
  });

  test('asks again after an error, and never without pictures', () async {
    var asked = 0;
    final prints = ServerCardPrints((_) async {
      asked++;
      return asked == 1
          ? Err(ApiError(code: .networkError, message: 'Gone.'))
          : Ok(file(5));
    });
    expect((await prints.printsOf(catalog())).isOk, isTrue);
    expect(asked, 0);
    final cards = catalog(pictures: 'https://example.com/');
    expect((await prints.printsOf(cards)).isOk, isFalse);
    expect((await prints.printsOf(cards)).valueOrNull, file(5));
  });

  test('takes no other file for prints, and asks again', () async {
    final answers = [
      utf8.encode('<html>\nNot here'),
      file(3).sublist(9),
      file(3),
    ];
    final prints = ServerCardPrints((_) async => Ok(answers.removeAt(0)));
    final cards = catalog(pictures: 'https://example.com/');
    expect((await prints.printsOf(cards)).valueOrNull, isNull);
    expect((await prints.printsOf(cards)).valueOrNull, isNull);
    expect((await prints.printsOf(cards)).valueOrNull, file(3));
  });
}
