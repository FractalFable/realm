import 'dart:convert';

import 'package:corsair_core/src/ability.dart';
import 'package:corsair_core/src/card_catalog.dart';
import 'package:corsair_core/src/deck.dart';
import 'package:corsair_core/src/game_state.dart';
import 'package:corsair_core/src/rng.dart';
import 'package:corsair_core/src/starter_pack.dart';
import 'package:test/test.dart';

CardPackManifest _buildTestManifest({
  Uri? imageBaseUrl,
  Set<String> bannedBaseIds = const {'TST-BAN', 'TST-LBAN'},
  Map<String, int> restrictedBaseIds = const {'TST-RES1': 1, 'TST-RES2': 2},
}) {
  final cards = <CardDefinition>[
    CardDefinition(
      id: 'TST-L01',
      name: 'Red Captain',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 5,
      attributes: const {.strike},
      traits: const ['Corsair'],
      imagePath: 'leaders/tst_l01.png',
    ),
    CardDefinition(
      id: 'TST-L02',
      name: 'Twin Tide Captain',
      type: .leader,
      colors: const {.red, .blue},
      power: 5000,
      life: 4,
      attributes: const {.slash},
      traits: const ['Corsair', 'Fleet'],
    ),
    CardDefinition(
      id: 'TST-LBAN',
      name: 'Forbidden Captain',
      type: .leader,
      colors: const {.red},
      power: 5000,
      life: 5,
    ),
    CardDefinition(
      id: 'TST-001',
      name: 'Deckhand',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      counter: 1000,
      attributes: const {.strike},
      traits: const ['Corsair'],
      keywords: const {.rush},
      effectText: '[Rush]',
      abilities: const [
        CardAbility(
          id: 'deckhand_draw',
          trigger: .onPlay,
          effects: [DrawCardsEffect(1)],
        ),
      ],
      imagePath: '/chars/tst_001.png',
    ),
    CardDefinition(
      id: 'TST-001_p1',
      name: 'Deckhand (Alt)',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 2000,
      counter: 1000,
      traits: const ['Corsair'],
      imagePath: '../secret.png',
    ),
    CardDefinition(
      id: 'TST-002',
      name: 'Lookout',
      type: .character,
      colors: const {.red},
      cost: 2,
      power: 3000,
      counter: 2000,
      imagePath: 'https://evil.example/tst_002.png',
    ),
    for (var i = 3; i <= 14; i++)
      CardDefinition(
        id: 'TST-${i.toString().padLeft(3, '0')}',
        name: 'Red Sailor $i',
        type: .character,
        colors: const {.red},
        cost: 2,
        power: 3000,
        counter: 1000,
      ),
    CardDefinition(
      id: 'TST-B01',
      name: 'Blue Navigator',
      type: .character,
      colors: const {.blue},
      cost: 2,
      power: 3000,
      counter: 1000,
      imagePath: 'sub/../../etc/passwd',
    ),
    CardDefinition(
      id: 'TST-RB01',
      name: 'Red-Blue Officer',
      type: .character,
      colors: const {.red, .blue},
      cost: 3,
      power: 4000,
      imagePath: 'http://evil.example/img.png',
    ),
    CardDefinition(
      id: 'TST-G01',
      name: 'Green Scout',
      type: .character,
      colors: const {.green},
      cost: 2,
      power: 3000,
    ),
    CardDefinition(
      id: 'TST-BAN',
      name: 'Banned Relic',
      type: .character,
      colors: const {.red},
      cost: 1,
      power: 5000,
    ),
    CardDefinition(
      id: 'TST-RES1',
      name: 'Limited Ace',
      type: .character,
      colors: const {.red},
      cost: 4,
      power: 6000,
    ),
    CardDefinition(
      id: 'TST-RES1_p1',
      name: 'Limited Ace (Alt)',
      type: .character,
      colors: const {.red},
      cost: 4,
      power: 6000,
    ),
    CardDefinition(
      id: 'TST-RES2',
      name: 'Semi-Limited Mate',
      type: .character,
      colors: const {.red},
      cost: 3,
      power: 5000,
    ),
    CardDefinition(
      id: 'TST-E01',
      name: 'Broadside',
      type: .event,
      colors: const {.red},
      cost: 1,
      effectText: '[Main] Draw 1.',
      triggerText: '[Trigger] Draw 1.',
      abilities: const [
        CardAbility(
          id: 'broadside_main',
          trigger: .onPlay,
          effects: [DrawCardsEffect(1)],
        ),
        CardAbility(
          id: 'broadside_trig',
          trigger: .lifeTrigger,
          effects: [DrawCardsEffect(1)],
        ),
      ],
    ),
    CardDefinition(
      id: 'TST-S01',
      name: 'Flagship',
      type: .stage,
      colors: const {.red},
      cost: 1,
    ),
  ];
  return CardPackManifest(
    packId: 'test-pack',
    name: 'Test Pack',
    version: '1.0.0',
    imageBaseUrl: imageBaseUrl ?? Uri.parse('https://cdn.example.com/cards'),
    cards: cards,
    bannedBaseIds: bannedBaseIds,
    restrictedBaseIds: restrictedBaseIds,
  );
}

String _validRedDeckText({List<String> extraLines = const []}) {
  final lines = <String>[
    '1xTST-L01',
    '2xTST-001',
    '2xTST-001_p1',
    for (var i = 2; i <= 12; i++) '4xTST-${i.toString().padLeft(3, '0')}',
    '2xTST-013',
    ...extraLines,
  ];
  return lines.join('\n');
}

void main() {
  test('the fingerprint tells whether any card is different', () {
    final cards = buildStarterPackManifest().cards;
    String of(Iterable<CardDefinition> cards) => CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'own',
        name: 'Example Pack',
        version: '1',
        cards: cards.toList(),
      ),
    ).fingerprint;
    CardDefinition edited(CardDefinition card, String key, Object value) =>
        CardDefinition.fromJson({...card.toJson(), key: value});

    final original = of(cards);
    expect(of(cards.reversed), original);
    expect(
      of([
        for (final card in cards)
          CardDefinition.fromJson(
            jsonDecode(jsonEncode(card.toJson())) as Map<String, Object?>,
          ),
      ]),
      original,
    );
    expect(of(cards.skip(1)), isNot(original));
    expect(
      of([edited(cards.first, 'life', 9), ...cards.skip(1)]),
      isNot(original),
    );
    expect(
      of([
        ...cards.take(5),
        edited(cards[5], 'effectText', 'New.'),
        ...cards.skip(6),
      ]),
      isNot(original),
    );
  });

  group('CardPackManifest & CardCatalog', () {
    test('toJson / fromJson round-trips manifest, cards, and banlist', () {
      final manifest = _buildTestManifest();
      final encoded = manifest.toJson();
      final decoded = CardPackManifest.fromJson(encoded);

      expect(decoded.packId, equals('test-pack'));
      expect(decoded.name, equals('Test Pack'));
      expect(decoded.version, equals('1.0.0'));
      expect(
        decoded.imageBaseUrl,
        equals(Uri.parse('https://cdn.example.com/cards')),
      );
      expect(decoded.cards.length, equals(manifest.cards.length));
      expect(decoded.bannedBaseIds, equals({'TST-BAN', 'TST-LBAN'}));
      expect(decoded.restrictedBaseIds, equals({'TST-RES1': 1, 'TST-RES2': 2}));

      final catalog = CardCatalog.fromManifest(decoded);
      final deckhand = catalog.require('tst-001');
      expect(deckhand.id, equals('TST-001'));
      expect(deckhand.baseCardId, equals('TST-001'));
      expect(deckhand.keywords, equals({CardKeyword.rush}));
      expect(deckhand.attributes, equals({CardAttribute.strike}));
      expect(deckhand.traits, equals(['Corsair']));
      expect(deckhand.counter, equals(1000));
      expect(deckhand.abilities.length, equals(1));
      expect(deckhand.abilities.first.id, equals('deckhand_draw'));
      expect(deckhand.imagePath, equals('/chars/tst_001.png'));
      expect(deckhand.setCode, equals('TST'));
    });

    test('the picture of Energy comes from the first pack that has one', () {
      CardPackManifest pack(String id, String? path, {String? base}) =>
          CardPackManifest.fromJson({
            'packId': id,
            'name': 'Example Pack',
            'version': '1',
            'imageBaseUrl': ?base,
            'energyImagePath': ?path,
            'cards': const <Object?>[],
          });
      const base = 'https://example.com/cards';
      Uri? of(List<CardPackManifest> packs) =>
          CardCatalog.merge(packs).energyImageUri;

      expect(of([pack('a', null, base: base)]), isNull);
      expect(of([pack('a', 'one.webp')]), isNull);
      for (final unsafe in [
        '../one.webp',
        'https://example.com/x',
        '//x',
        ' ',
      ]) {
        expect(of([pack('a', unsafe, base: base)]), isNull, reason: unsafe);
      }
      final own = pack('b', 'energy/one.webp', base: base);
      final picture = Uri.parse('https://example.com/cards/energy/one.webp');
      expect(of([own]), picture);
      expect(of([pack('a', null, base: base), own]), picture);
      expect(of([CardPackManifest.fromJson(own.toJson())]), picture);
    });

    test('keeps the powers of the names of all packs', () {
      CardPackManifest pack(String id, Map<String, String>? powers) =>
          CardPackManifest.fromJson({
            'packId': id,
            'name': 'Example Pack',
            'version': '1',
            'powers': ?powers,
            'cards': const <Object?>[],
          });
      Map<String, String> of(List<CardPackManifest> packs) =>
          CardCatalog.merge(packs).manifest.powers;

      final own = pack('a', {'Captain Example': 'fire'});
      expect(of([pack('b', null)]), isEmpty);
      expect(pack('b', null).toJson(), isNot(contains('powers')));
      expect(of([CardPackManifest.fromJson(own.toJson())]), {
        'Captain Example': 'fire',
      });
      expect(
        of([
          own,
          pack('b', {'Mate Example': 'ice'}),
        ]),
        {'Captain Example': 'fire', 'Mate Example': 'ice'},
      );
    });

    test('fromJson accepts HTTPS and loopback imageBaseUrl', () {
      final baseJson = _buildTestManifest().toJson();

      final https = CardPackManifest.fromJson({
        ...baseJson,
        'imageBaseUrl': 'https://images.example.com/set1',
      });
      expect(
        https.imageBaseUrl,
        equals(Uri.parse('https://images.example.com/set1')),
      );

      final localhost = CardPackManifest.fromJson({
        ...baseJson,
        'imageBaseUrl': 'http://localhost:8080/cards',
      });
      expect(
        localhost.imageBaseUrl,
        equals(Uri.parse('http://localhost:8080/cards')),
      );

      final loopbackIp = CardPackManifest.fromJson({
        ...baseJson,
        'imageBaseUrl': 'http://127.0.0.1:9000/cards',
      });
      expect(
        loopbackIp.imageBaseUrl,
        equals(Uri.parse('http://127.0.0.1:9000/cards')),
      );

      final absent = CardPackManifest.fromJson({
        ...baseJson,
        'imageBaseUrl': null,
      });
      expect(absent.imageBaseUrl, isNull);
    });

    test('fromJson rejects non-HTTPS non-loopback imageBaseUrl', () {
      final baseJson = _buildTestManifest().toJson();

      for (final badUrl in [
        'http://cdn.example.com/cards',
        'ftp://cdn.example.com/cards',
        'file:///etc/passwd',
      ]) {
        expect(
          () =>
              CardPackManifest.fromJson({...baseJson, 'imageBaseUrl': badUrl}),
          throwsArgumentError,
          reason: 'Should reject $badUrl',
        );
      }
    });

    test('imageUriFor resolves safe paths and rejects traversal/schemes', () {
      final manifest = _buildTestManifest(
        imageBaseUrl: Uri.parse('https://cdn.example.com/cards'),
      );
      final catalog = CardCatalog.fromManifest(manifest);

      expect(
        catalog.imageUriFor(catalog.require('TST-L01')),
        equals(Uri.parse('https://cdn.example.com/cards/leaders/tst_l01.png')),
      );
      expect(
        catalog.imageUriFor(catalog.require('TST-001')),
        equals(Uri.parse('https://cdn.example.com/cards/chars/tst_001.png')),
      );

      // No imagePath configured -> null
      expect(catalog.imageUriFor(catalog.require('TST-L02')), isNull);

      // Path traversal with '..' -> null
      expect(catalog.imageUriFor(catalog.require('TST-001_P1')), isNull);
      expect(catalog.imageUriFor(catalog.require('TST-B01')), isNull);

      // Scheme injection with '://' -> null
      expect(catalog.imageUriFor(catalog.require('TST-002')), isNull);
      expect(catalog.imageUriFor(catalog.require('TST-RB01')), isNull);

      // Manifest without imageBaseUrl -> null
      final noBaseCatalog = CardCatalog.fromManifest(
        CardPackManifest(
          packId: 'no-base',
          name: 'No Base',
          version: '1.0.0',
          cards: manifest.cards,
        ),
      );
      expect(
        noBaseCatalog.imageUriFor(noBaseCatalog.require('TST-L01')),
        isNull,
      );
    });

    test('catalog search and require lookup work as expected', () {
      final catalog = CardCatalog.fromManifest(_buildTestManifest());

      expect(() => catalog.require('NOPE-999'), throwsStateError);
      expect(catalog['tst-l01']?.id, equals('TST-L01'));

      final redEvents = catalog.search(color: .red, type: .event);
      expect(redEvents.map((c) => c.id), equals(['TST-E01']));

      final corsairs = catalog.search(query: 'corsair', type: .character);
      expect(corsairs.map((c) => c.id), containsAll(['TST-001', 'TST-001_P1']));
    });
  });

  group('normalizeBaseCardId & copy limits', () {
    test('normalizes alt-art suffixes and case', () {
      expect(normalizeBaseCardId('SET01-001'), equals('SET01-001'));
      expect(normalizeBaseCardId('SET01-001_p1'), equals('SET01-001'));
      expect(normalizeBaseCardId('  set01-001_sp2  '), equals('SET01-001'));
      expect(normalizeBaseCardId('EX01-012_r1_aa'), equals('EX01-012'));
    });

    test('CardCatalog.maxCopiesFor resolves limits across alt-art IDs', () {
      final catalog = CardCatalog.fromManifest(_buildTestManifest());

      expect(catalog.maxCopiesFor('TST-001'), equals(4));
      expect(catalog.maxCopiesFor('TST-001_p1'), equals(4));
      expect(catalog.maxCopiesFor('TST-BAN'), equals(0));
      expect(catalog.maxCopiesFor('TST-BAN_p1'), equals(0));
      expect(catalog.maxCopiesFor('TST-RES1'), equals(1));
      expect(catalog.maxCopiesFor('TST-RES1_p1'), equals(1));
      expect(catalog.maxCopiesFor('TST-RES2'), equals(2));
    });
  });

  group('parseDeckListText, formatDeckListText, and validateDeck', () {
    late CardCatalog catalog;

    setUp(() {
      catalog = CardCatalog.fromManifest(_buildTestManifest());
    });

    test('parses valid 50-card deck ignoring comments and blank lines', () {
      final text =
          '''
// Red aggro deck
# Built for testing

  1xTST-L01  

2xTST-001
2X tst-001_p1
${[for (var i = 2; i <= 12; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
2xTST-013
''';
      final result = parseDeckListText(text, catalog: catalog, name: 'Aggro');
      expect(result.isValid, isTrue, reason: '${result.issues}');
      expect(result.issues, isEmpty);
      expect(result.deck, isNotNull);
      expect(result.deck!.name, equals('Aggro'));
      expect(result.deck!.leaderId, equals('TST-L01'));
      expect(result.deck!.mainDeckCount, equals(50));
      expect(result.deck!.expandMainDeck().length, equals(50));
    });

    test('formatDeckListText produces canonical output that round-trips', () {
      final parsed = parseDeckListText(_validRedDeckText(), catalog: catalog);
      expect(parsed.isValid, isTrue);

      final formatted = formatDeckListText(parsed.deck!);
      final lines = formatted.split('\n');
      expect(lines.first, equals('1xTST-L01'));
      expect(lines[1], equals('2xTST-001'));
      expect(lines[2], equals('2xTST-001_P1'));

      final reparsed = parseDeckListText(formatted, catalog: catalog);
      expect(reparsed.isValid, isTrue);
      expect(reparsed.deck!.leaderId, equals(parsed.deck!.leaderId));
      expect(reparsed.deck!.mainDeck, equals(parsed.deck!.mainDeck));
    });

    test('DeckList JSON round-trip preserves entries', () {
      final parsed = parseDeckListText(_validRedDeckText(), catalog: catalog);
      final decoded = DeckList.fromJson(parsed.deck!.toJson());
      expect(decoded.name, equals(parsed.deck!.name));
      expect(decoded.leaderId, equals(parsed.deck!.leaderId));
      expect(decoded.mainDeck, equals(parsed.deck!.mainDeck));
    });

    test('reports syntax errors and non-positive counts', () {
      final text =
          '''
1xTST-L01
not a valid line
0xTST-001
${[for (var i = 2; i <= 13; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
2xTST-014
''';
      final result = parseDeckListText(text, catalog: catalog);
      expect(result.isValid, isFalse);
      expect(
        result.issues.map((i) => i.code),
        containsAll([
          DeckIssueCode.syntaxError,
          DeckIssueCode.nonPositiveCount,
        ]),
      );
    });

    test('reports missing leader and returns null deck', () {
      final text = [
        for (var i = 2; i <= 13; i++) '4xTST-${i.toString().padLeft(3, '0')}',
        '2xTST-014',
      ].join('\n');
      final result = parseDeckListText(text, catalog: catalog);
      expect(result.isValid, isFalse);
      expect(result.deck, isNull);
      expect(
        result.issues.map((i) => i.code),
        contains(DeckIssueCode.missingLeader),
      );
    });

    test('reports multiple leaders (two leaders or count > 1)', () {
      final twoLeaders = parseDeckListText(
        '${_validRedDeckText()}\n1xTST-L02',
        catalog: catalog,
      );
      expect(twoLeaders.isValid, isFalse);
      expect(
        twoLeaders.issues.map((i) => i.code),
        contains(DeckIssueCode.multipleLeaders),
      );

      final doubledLeader = parseDeckListText(
        '2xTST-L01\n4xTST-002',
        catalog: catalog,
      );
      expect(doubledLeader.isValid, isFalse);
      expect(
        doubledLeader.issues.map((i) => i.code),
        contains(DeckIssueCode.multipleLeaders),
      );
    });

    test('reports wrong main deck size (< 50 and > 50)', () {
      final tooSmall = parseDeckListText(
        '1xTST-L01\n4xTST-002',
        catalog: catalog,
      );
      expect(tooSmall.isValid, isFalse);
      expect(
        tooSmall.issues.map((i) => i.code),
        contains(DeckIssueCode.wrongMainDeckSize),
      );

      final tooBig = parseDeckListText(
        _validRedDeckText(extraLines: const ['1xTST-014']),
        catalog: catalog,
      );
      expect(tooBig.isValid, isFalse);
      expect(
        tooBig.issues.map((i) => i.code),
        contains(DeckIssueCode.wrongMainDeckSize),
      );
    });

    test('enforces leader color identity for mono and dual-color leaders', () {
      final monoWithBlue = parseDeckListText('''
1xTST-L01
4xTST-B01
${[for (var i = 2; i <= 12; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
2xTST-013
''', catalog: catalog);
      expect(monoWithBlue.isValid, isFalse);
      expect(
        monoWithBlue.issues.any(
          (i) => i.code == .colorMismatch && i.cardId == 'TST-B01',
        ),
        isTrue,
      );

      final dualValid = parseDeckListText('''
1xTST-L02
4xTST-B01
4xTST-RB01
${[for (var i = 2; i <= 11; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
2xTST-012
''', catalog: catalog);
      expect(dualValid.isValid, isTrue, reason: '${dualValid.issues}');

      final dualWithGreen = parseDeckListText('''
1xTST-L02
4xTST-G01
${[for (var i = 2; i <= 12; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
2xTST-013
''', catalog: catalog);
      expect(dualWithGreen.isValid, isFalse);
      expect(
        dualWithGreen.issues.any(
          (i) => i.code == .colorMismatch && i.cardId == 'TST-G01',
        ),
        isTrue,
      );
    });

    test('rejects 5+ copies merged across base and alt-art printings', () {
      final text =
          '''
1xTST-L01
3xTST-001
2xTST-001_p1
${[for (var i = 2; i <= 12; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
1xTST-013
''';
      final result = parseDeckListText(text, catalog: catalog);
      expect(result.isValid, isFalse);
      expect(
        result.issues.any(
          (i) => i.code == .copyLimitExceeded && i.cardId == 'TST-001',
        ),
        isTrue,
      );
    });

    test('rejects banned main-deck cards and banned leaders', () {
      final bannedMain = parseDeckListText('''
1xTST-L01
1xTST-BAN
${[for (var i = 2; i <= 13; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
1xTST-014
''', catalog: catalog);
      expect(bannedMain.isValid, isFalse);
      expect(
        bannedMain.issues.any(
          (i) => i.code == .bannedCard && i.cardId == 'TST-BAN',
        ),
        isTrue,
      );

      final bannedLeader = parseDeckListText('''
1xTST-LBAN
${[for (var i = 2; i <= 13; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
2xTST-014
''', catalog: catalog);
      expect(bannedLeader.isValid, isFalse);
      expect(
        bannedLeader.issues.any(
          (i) => i.code == .bannedCard && i.cardId == 'TST-LBAN',
        ),
        isTrue,
      );
    });

    test('enforces restricted card copy limits including across alt-arts', () {
      final legalRestricted = parseDeckListText('''
1xTST-L01
1xTST-RES1
2xTST-RES2
${[for (var i = 2; i <= 12; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
3xTST-013
''', catalog: catalog);
      expect(
        legalRestricted.isValid,
        isTrue,
        reason: '${legalRestricted.issues}',
      );

      final exceededRestricted = parseDeckListText('''
1xTST-L01
1xTST-RES1
1xTST-RES1_p1
${[for (var i = 2; i <= 13; i++) '4xTST-${i.toString().padLeft(3, '0')}'].join('\n')}
''', catalog: catalog);
      expect(exceededRestricted.isValid, isFalse);
      expect(
        exceededRestricted.issues.any(
          (i) => i.code == .copyLimitExceeded && i.cardId == 'TST-RES1',
        ),
        isTrue,
      );
    });

    test('validateDeck catches invalidLeaderType and leaderInMainDeck', () {
      final badDeck = DeckList(
        name: 'Bad',
        leaderId: 'TST-001',
        mainDeck: [
          const DeckEntry(cardId: 'TST-L01', count: 1),
          const DeckEntry(cardId: 'UNKNOWN-999', count: 49),
        ],
      );
      final issues = validateDeck(badDeck, catalog);
      expect(
        issues.map((i) => i.code),
        containsAll([
          DeckIssueCode.invalidLeaderType,
          DeckIssueCode.leaderInMainDeck,
          DeckIssueCode.unknownCard,
        ]),
      );
    });
  });

  group('GameFormat & CardCatalog.merge', () {
    CardPackManifest packBManifest({
      Uri? imageBaseUrl,
      String cardId = 'EXB-001',
      List<GameFormat> formats = const [],
      Set<String> bannedBaseIds = const {},
      Map<String, int> restrictedBaseIds = const {},
    }) => CardPackManifest(
      packId: 'pack-b',
      name: 'Expansion B',
      version: '1.0.0',
      imageBaseUrl: imageBaseUrl,
      bannedBaseIds: bannedBaseIds,
      restrictedBaseIds: restrictedBaseIds,
      formats: formats,
      cards: [
        CardDefinition(
          id: 'EXB-L01',
          name: 'Expansion Captain',
          type: .leader,
          colors: const {.red},
          power: 5000,
          life: 5,
        ),
        CardDefinition(
          id: cardId,
          name: 'Expansion Deckhand',
          type: .character,
          colors: const {.red},
          cost: 2,
          power: 3000,
          counter: 1000,
          imagePath: 'chars/exb_001.png',
        ),
      ],
    );

    test('GameFormat round-trips JSON and rejects invalid args', () {
      final format = GameFormat(
        id: 'block-1',
        name: 'Block 1',
        packIds: const {'test-pack'},
        bannedBaseIds: const {'tst-ban_p1'},
        restrictedBaseIds: const {'tst-001_p1': 2},
      );
      final manifest = CardPackManifest(
        packId: 'fmt-pack',
        name: 'Format Pack',
        version: '1.0.0',
        cards: _buildTestManifest().cards,
        formats: [format],
      );
      final decoded = CardPackManifest.fromJson(manifest.toJson());
      expect(decoded.formats, hasLength(1));
      final df = decoded.formats.single;
      expect(df.id, 'block-1');
      expect(df.name, 'Block 1');
      expect(df.packIds, {'test-pack'});
      expect(df.bannedBaseIds, {'TST-BAN'});
      expect(df.restrictedBaseIds, {'TST-001': 2});
      expect(df.allowsPack('test-pack'), isTrue);
      expect(df.allowsPack('pack-b'), isFalse);

      expect(() => GameFormat(id: ' ', name: 'Bad'), throwsArgumentError);
      expect(
        () => GameFormat(id: 'a', name: 'Bad', restrictedBaseIds: {'X-1': -1}),
        throwsArgumentError,
      );
      expect(
        () => GameFormat.fromJson({
          'id': 'bad',
          'name': 'Bad',
          'restrictedBaseIds': {'X-1': -1},
        }),
        throwsArgumentError,
      );
      expect(
        () => GameFormat.fromJson({
          'id': 'bad',
          'name': 'Bad',
          'restrictedBaseIds': {'X-1': 'two'},
        }),
        throwsArgumentError,
      );
    });

    test('merge combines packs, tracks packId, and isolates imageBaseUrl', () {
      final packA = _buildTestManifest(
        imageBaseUrl: Uri.parse('https://a.example.com/cards'),
        restrictedBaseIds: const {'TST-RES1': 2},
      );
      final packB = packBManifest(
        restrictedBaseIds: const {'TST-RES1': 1},
        bannedBaseIds: const {'TST-014'},
        formats: [
          GameFormat(
            id: 'standard',
            name: 'Standard',
            packIds: const {'test-pack', 'pack-b'},
          ),
        ],
      );
      final merged = CardCatalog.merge([packA, packB]);
      expect(merged.packs, hasLength(2));
      expect(merged.packIdFor('TST-L01'), 'test-pack');
      expect(merged.packIdFor('exb-001'), 'pack-b');
      expect(merged.packIdFor('MISSING'), isNull);
      expect(
        merged.formatById('standard', now: DateTime.utc(2027))?.name,
        'Standard',
      );
      expect(merged.maxCopiesFor('TST-RES1'), 1);
      expect(merged.maxCopiesFor('TST-014'), 0);
      expect(
        merged.imageUriFor(merged.require('TST-L01')),
        Uri.parse('https://a.example.com/cards/leaders/tst_l01.png'),
      );
      // Pack B has no imageBaseUrl so it must not inherit Pack A's base URL.
      expect(merged.imageUriFor(merged.require('EXB-001')), isNull);
    });

    test('merge merges formats sharing an id using strictest limits', () {
      final packA = CardPackManifest(
        packId: 'pack-a',
        name: 'Pack A',
        version: '1.0.0',
        cards: [_buildTestManifest().cards.first],
        formats: [
          GameFormat(
            id: 'shared',
            name: 'Shared',
            packIds: const {'pack-a'},
            bannedBaseIds: const {'TST-002'},
            restrictedBaseIds: const {'TST-001': 3},
          ),
        ],
      );
      final packB = packBManifest(
        formats: [
          GameFormat(
            id: 'shared',
            name: 'Shared Duplicate',
            packIds: const {'pack-b'},
            bannedBaseIds: const {'TST-003'},
            restrictedBaseIds: const {'TST-001': 1},
          ),
        ],
      );
      final merged = CardCatalog.merge([packA, packB]);
      final shared = merged.formatById('shared', now: DateTime.utc(2027))!;
      expect(shared.packIds, {'pack-a', 'pack-b'});
      expect(shared.bannedBaseIds, {'TST-002', 'TST-003'});
      expect(shared.restrictedBaseIds, {'TST-001': 1});
    });

    test('merge rejects empty list and duplicate card IDs', () {
      expect(() => CardCatalog.merge(const []), throwsArgumentError);
      expect(
        () => CardCatalog.merge([
          _buildTestManifest(),
          packBManifest(cardId: 'TST-001'),
        ]),
        throwsArgumentError,
      );
      final dupSingle = CardPackManifest(
        packId: 'dup',
        name: 'Dup',
        version: '1.0.0',
        cards: [
          _buildTestManifest().cards.first,
          _buildTestManifest().cards.first,
        ],
      );
      expect(() => CardCatalog.merge([dupSingle]), throwsArgumentError);
    });

    test('validateDeck enforces format packs, bans, and restrictions', () {
      final merged = CardCatalog.merge([_buildTestManifest(), packBManifest()]);
      final parsed = parseDeckListText(_validRedDeckText(), catalog: merged);
      expect(parsed.isValid, isTrue);

      final packBOnly = GameFormat(
        id: 'pack-b-only',
        name: 'Pack B Only',
        packIds: const {'pack-b'},
      );
      final notInFormat = validateDeck(parsed.deck!, merged, format: packBOnly);
      expect(
        notInFormat.any(
          (i) => i.code == .cardNotInFormat && i.cardId == 'TST-L01',
        ),
        isTrue,
      );
      expect(
        notInFormat.any(
          (i) => i.code == .cardNotInFormat && i.cardId == 'TST-001',
        ),
        isTrue,
      );

      final restricted = GameFormat(
        id: 'tight',
        name: 'Tight',
        bannedBaseIds: const {'TST-002'},
        restrictedBaseIds: const {'TST-001': 2},
      );
      // Deck has 2x TST-001 + 2x TST-001_p1 = 4 copies, and 4x TST-002.
      final issues = validateDeck(parsed.deck!, merged, format: restricted);
      expect(
        issues.any((i) => i.code == .bannedCard && i.cardId == 'TST-002'),
        isTrue,
      );
      expect(
        issues.any(
          (i) => i.code == .restrictedExceeded && i.cardId == 'TST-001',
        ),
        isTrue,
      );
      // Default format (null) keeps deck legal.
      expect(validateDeck(parsed.deck!, merged), isEmpty);

      // Stricter catalog cap (1) beats looser format cap (2).
      final looserFormat = GameFormat(
        id: 'looser',
        name: 'Looser',
        restrictedBaseIds: const {'TST-RES1': 2},
      );
      final strictCatDeck = DeckList(
        name: 'OverCap',
        leaderId: 'TST-L01',
        mainDeck: [
          const DeckEntry(cardId: 'TST-RES1', count: 3),
          for (var i = 2; i <= 12; i++)
            DeckEntry(cardId: 'TST-${i.toString().padLeft(3, '0')}', count: 4),
          const DeckEntry(cardId: 'TST-013', count: 3),
        ],
      );
      final capIssues = validateDeck(
        strictCatDeck,
        merged,
        format: looserFormat,
      );
      final resIssue = capIssues.singleWhere((i) => i.cardId == 'TST-RES1');
      expect(resIssue.code, DeckIssueCode.copyLimitExceeded);
      expect(resIssue.message, contains('max 1'));
    });
  });

  group('SeededRng', () {
    test('produces identical sequences for the same seed', () {
      var a = SeededRng(42);
      var b = SeededRng(42);
      final seqA = <int>[];
      final seqB = <int>[];
      for (var i = 0; i < 20; i++) {
        final (va, na) = a.nextUint32();
        final (vb, nb) = b.nextUint32();
        seqA.add(va);
        seqB.add(vb);
        a = na;
        b = nb;
      }
      expect(seqA, equals(seqB));
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('normalizes seed 0 and restores identically via fromState', () {
      final zeroRng = SeededRng(0);
      expect(zeroRng.state, isNot(0));
      final (v1, next1) = zeroRng.nextUint32();
      final restored = SeededRng.fromState(zeroRng.state);
      final (v2, next2) = restored.nextUint32();
      expect(v1, equals(v2));
      expect(next1, equals(next2));
    });

    test('nextInt respects bounds and rejects non-positive max', () {
      var rng = SeededRng(1337);
      for (var i = 0; i < 100; i++) {
        final (value, next) = rng.nextInt(7);
        expect(value, inInclusiveRange(0, 6));
        rng = next;
      }
      expect(() => rng.nextInt(0), throwsRangeError);
      expect(() => rng.nextInt(-5), throwsRangeError);
    });

    test('shuffle is deterministic, non-mutating, and preserves elements', () {
      final input = [for (var i = 0; i < 30; i++) i];
      final snapshot = List<int>.of(input);

      final (shuffled1, rng1) = SeededRng(99).shuffle(input);
      final (shuffled2, rng2) = SeededRng(99).shuffle(input);
      final (shuffledDiff, _) = SeededRng(100).shuffle(input);

      expect(input, equals(snapshot));
      expect(shuffled1, equals(shuffled2));
      expect(rng1, equals(rng2));
      expect(shuffled1, isNot(equals(input)));
      expect(shuffled1, isNot(equals(shuffledDiff)));
      expect(List<int>.of(shuffled1)..sort(), equals(input));
    });
  });

  test('a card is found anew in each catalog, also after one lacks it', () {
    CardCatalog named(String name, {String id = 'TST-001'}) =>
        CardCatalog.fromManifest(
          CardPackManifest(
            packId: 'test',
            name: 'Test',
            version: '1',
            cards: [
              CardDefinition(
                id: id,
                name: name,
                type: .character,
                colors: const {.red},
                cost: 1,
                power: 1000,
              ),
            ],
          ),
        );
    final card = CardInstance(instanceId: 'a', cardId: 'TST-001');
    final lacking = named('Other', id: 'TST-002');

    expect(named('First').of(card).name, 'First');
    expect(() => lacking.of(card), throwsStateError);
    expect(() => lacking.of(card), throwsStateError);
    expect(named('Second').of(card.copyWith(rested: true)).name, 'Second');
  });
}
