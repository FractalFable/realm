import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);

  SavedDeckDto saved(
    String id, {
    String name = 'Mine',
    List<DeckEntry>? cards,
  }) => SavedDeckDto(
    id: id,
    name: name,
    leaderId: red.leaderId,
    mainDeck: cards ?? red.mainDeck,
    isValid: true,
    updatedAt: DateTime.utc(2027),
  );
  final [first, ...rest] = red.mainDeck;
  final few = rest.firstWhere((entry) => entry.count < 4);
  // One copy less of a card, and one more of another.
  final changed = [
    for (final entry in red.mainDeck)
      DeckEntry(
        cardId: entry.cardId,
        count: switch (entry) {
          _ when entry == first => entry.count - 1,
          _ when entry == few => entry.count + 1,
          _ => entry.count,
        },
      ),
  ];
  List<SoloDeck> decksOf(List<SavedDeckDto> saved) =>
      soloDecks(catalog: catalog, saved: saved);

  group('soloDecks', () {
    test('has the same decks as the setup of a match', () {
      final own = [
        saved('a'),
        saved('starter-red', name: red.name),
        saved('b', name: 'Too few cards', cards: rest),
      ];
      final decks = decksOf(own);
      expect(
        [for (final deck in decks) deck.deck.name],
        [
          for (final deck in soloOpponentDecks(
            catalog: catalog,
            ownDecks: [for (final deck in own) deck.toDeckList()],
          ))
            deck.name,
        ],
      );
      expect(decks.where((deck) => deck.isOwn).single.id, 'a');
    });

    test('tells a changed starter deck from the one it was', () {
      final decks = decksOf([
        saved('starter-red', name: red.name, cards: changed),
      ]);
      expect({for (final deck in decks) deck.id}, hasLength(decks.length));
      expect(decks.where((deck) => deck.deck.name == red.name), hasLength(2));
    });
  });

  group('randomSoloOpponent', () {
    final decks = decksOf([saved('a')]);
    final starters = {for (final d in catalog.starterDecks) d.deck.name};
    Set<String?> names(DeckList against, {Set<String> off = const {}}) {
      final random = Random(1);
      return {
        for (var i = 0; i < 300; i++)
          randomSoloOpponent(
            decks: decks,
            against: against,
            off: off,
            random: random,
          )?.name,
      };
    }

    test('is any deck but the one it plays against', () {
      expect(names(saved('a').toDeckList()), starters);
      expect(names(red), {...starters, 'Mine'}..remove(red.name));
    });

    test('is none that is off', () {
      expect(
        names(red, off: {'a', decks.last.id}),
        {...starters}..removeAll([red.name, decks.last.deck.name]),
      );
    });

    test('is the same deck if no other is on', () {
      final others = {for (final deck in decks.skip(1)) deck.id};
      expect(names(saved('a').toDeckList(), off: others), {'Mine'});
    });

    test('is any deck if all are off', () {
      final all = {for (final deck in decks) deck.id};
      expect(names(saved('a').toDeckList(), off: all), starters);
    });

    test('is nothing without decks', () {
      expect(randomSoloOpponent(decks: const [], against: red), isNull);
    });
  });

  group('BotDeckStore', () {
    late MemoryAppStorage storage;
    late BotDeckStore store;
    setUp(() => store = BotDeckStore(storage = MemoryAppStorage()));

    test('remembers what is off, and nothing once all are on', () {
      final decks = decksOf([saved('a')]);
      expect(store.offAmong(decks), isEmpty);
      expect(store.turn(decks.take(2), isOn: false), isTrue);
      expect(BotDeckStore(storage).offAmong(decks), {'a', decks[1].id});
      store.turn(decks, isOn: true);
      expect(storage.texts, isEmpty);
    });

    test('keeps a deck off when it changes, and then moves', () {
      store
        ..turn(decksOf([saved('a')]).take(1), isOn: false)
        ..offAmong(decksOf([saved('a', cards: changed)]));
      expect(store.offAmong(decksOf([saved('b', cards: changed)])), {'b'});
      expect(store.loadAll().keys, ['b']);
    });

    test('a deleted copy does not turn the other one off again', () {
      final only = decksOf([saved('a')]);
      store
        ..turn(decksOf([saved('a'), saved('b')]).take(2), isOn: false)
        ..offAmong(only)
        ..turn(only.take(1), isOn: true);
      expect(store.offAmong(only), isEmpty);
    });

    test('a deleted deck is not in a backup, nor in the way of one', () {
      final none = decksOf(const []);
      store.turn(decksOf([saved('a')]).take(1), isOn: false);
      expect(store.loadKnown(none), isEmpty);
      final backup = {none.first.id: ''};
      expect(store.covers(backup, none), isFalse);
      expect(store.restore(backup, none), isTrue);
      expect(store.offAmong(none), {none.first.id});
      // It may only be in an account that is signed out.
      expect(store.offAmong(decksOf([saved('a')])), contains('a'));
    });

    test('leaves a copy on', () {
      store.turn(decksOf([saved('a')]).take(1), isOn: false);
      expect(store.offAmong(decksOf([saved('a'), saved('b')])), {'a'});
    });

    test('keeps decks off that are not there at the moment', () {
      store
        ..turn(decksOf([saved('a')]).take(1), isOn: false)
        ..offAmong(decksOf(const []))
        ..turn(decksOf(const []), isOn: true);
      expect(store.offAmong(decksOf([saved('a')])), {'a'});
    });

    test('changes nothing on a full device', () {
      final decks = decksOf(const []);
      store.turn(decks.take(1), isOn: false);
      storage.isFull = true;
      expect(store.turn(decks, isOn: false), isFalse);
      expect(store.offAmong(decks), {decks.first.id});
    });

    test('starts again with a damaged text', () {
      for (final text in ['{', '[]', '{"a":1}']) {
        storage.write('bot_decks_off', text);
        expect(store.loadAll(), isEmpty);
      }
    });

    test('takes a backup only if nothing was chosen here', () {
      final decks = decksOf([saved('a')]);
      store.turn(decks.take(1), isOn: false);
      final backup = store.loadKnown(decks);
      final there = decksOf([saved('b')]);
      final other = BotDeckStore(MemoryAppStorage());
      expect(other.covers(backup, there), isFalse);
      expect(other.restore(backup, there), isTrue);
      // The deck has come back with another ID.
      expect(other.offAmong(there), {'b'});
      expect(other.covers(backup, there), isTrue);
      other
        ..turn(there, isOn: true)
        ..turn(decks.skip(1).take(1), isOn: false);
      expect(other.covers(backup, there), isFalse);
      expect(other.restore(backup, there), isNull);
      expect(other.offAmong(decks), {decks[1].id});
    });
  });
}
