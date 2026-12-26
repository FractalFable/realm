import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  late MemoryAppStorage storage;
  setUp(() => storage = MemoryAppStorage());

  /// The app after it has opened again on the same device.
  LocalDeckRepository open([CardCatalog? catalog]) =>
      LocalDeckRepository(catalog: catalog, storage: storage);

  SaveDeckRequest request(String name, {String? id, CardColor color = .red}) {
    final deck = buildStarterDeck(color);
    return SaveDeckRequest(
      id: id,
      name: name,
      leaderId: deck.leaderId,
      mainDeck: deck.mainDeck,
    );
  }

  Future<List<SavedDeckDto>> list(LocalDeckRepository decks) async =>
      (await decks.listDecks()).valueOrNull!;

  test('keeps new, changed, and deleted decks after a restart', () async {
    final first = open();
    final own = (await first.saveDeck(request('Mine'))).valueOrNull!;
    await first.saveDeck(request('My red', id: 'starter-red'));
    await first.deleteDeck('starter-blue');

    final decks = await list(open());
    expect(decks.first.name, 'My red', reason: 'keeps its place');
    expect(decks.last.id, own.id);
    expect(decks.last.mainDeck.length, own.mainDeck.length);
    expect(decks.map((deck) => deck.id), isNot(contains('starter-blue')));
    expect(decks, hasLength(CardColor.values.length));
  });

  test('gives each new deck its own id, also in two tabs', () async {
    final one = open();
    final two = open();
    await one.saveDeck(request('One'));
    await two.saveDeck(request('Two'));
    await one.saveDeck(request('Three'));
    final own = open().ownDecks;
    expect(own.map((deck) => deck.name), ['One', 'Two', 'Three']);
    expect({for (final deck in own) deck.id}, hasLength(3));

    // Nor one of a deck that has gone.
    await one.deleteDeck(own.first.id);
    final next = (await one.saveDeck(request('Four'))).valueOrNull!;
    expect(own.map((deck) => deck.id), isNot(contains(next.id)));
  });

  test('forgets a deck only as it was', () async {
    var now = DateTime.utc(2026);
    final decks = LocalDeckRepository(storage: storage, clock: () => now);
    final old = (await decks.saveDeck(request('Old'))).valueOrNull!;
    now = DateTime.utc(2027);
    await decks.saveDeck(request('New', id: old.id));
    decks.forgetOwn(old.id, ifSavedAt: old.updatedAt);
    expect(decks.ownDecks.single.name, 'New');
  });

  test('stores no starter deck that the player left alone', () async {
    await open().saveDeck(request('Mine'));
    expect(storage.texts.values.single, isNot(contains('starter-')));
    // So a version with more cards brings its new starter deck.
    final ids = (await list(open(buildDefaultCorsairCatalog())))
        .map((deck) => deck.id);
    expect(ids, contains('starter-ex02-tidebreak'));
  });

  test('checks a stored deck against the cards of today', () async {
    final both = open(buildDefaultCorsairCatalog());
    final deck = buildEx02StarterDeck();
    final saved = await both.saveDeck(
      SaveDeckRequest(
        name: 'Tides',
        leaderId: deck.leaderId,
        mainDeck: deck.mainDeck,
      ),
    );
    expect(saved.valueOrNull?.isValid, isTrue);
    expect(open().ownDecks.single.isValid, isFalse);
  });

  test('forgetting a changed starter deck brings back the original', () async {
    final decks = open();
    await decks.saveDeck(request('My red', id: 'starter-red'));
    decks.forgetOwn('starter-red');
    expect((await list(decks)).first.name, buildStarterDeck(.red).name);
  });

  test('says so when there is no room, and keeps what was there', () async {
    final decks = open();
    await decks.saveDeck(request('Mine'));
    storage.isFull = true;
    expect((await decks.saveDeck(request('More'))).isOk, isFalse);
    expect((await decks.deleteDeck('starter-red')).isOk, isFalse);
    expect(decks.ownDecks.single.name, 'Mine');
    expect(await list(decks), hasLength(CardColor.values.length + 1));
  });

  test('starts afresh from damaged storage, and saves the rest', () async {
    for (final text in ['', '{', '[]', '{"own":1}']) {
      storage.write('decks', text);
      expect(await list(open()), hasLength(CardColor.values.length));
    }
    await open().saveDeck(request('Mine'));
    final good = storage.read('decks')!;
    storage.write('decks', good.replaceFirst('"own":[', '"own":[{"id":7},'));
    expect(open().ownDecks.single.name, 'Mine');
  });
}
