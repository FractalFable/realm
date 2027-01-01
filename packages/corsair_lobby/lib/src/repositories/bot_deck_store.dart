import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:realm_client/realm_client.dart';

import '../solo_deck.dart';

/// Keeps on this device which decks the bot does not get by chance.
class const BotDeckStore(final AppStorage _storage) {
  static const _name = 'bot_decks_off';

  /// The IDs of those of [decks] that are off.
  ///
  /// A deck of the player gets another ID when it moves to an account or comes
  /// back from a backup. It is then known by its name and cards, and stays off.
  Set<String> offAmong(List<SoloDeck> decks) {
    final all = loadAll();
    final next = {...all};
    final ids = {for (final deck in decks) deck.id};
    for (final SoloDeck(:id, :deck) in decks.where((deck) => deck.isOwn)) {
      final mark = _markOf(deck);
      final isOff = next.containsKey(id);
      // All of them, or a deleted copy would turn this one off again later.
      final count = next.length;
      next.removeWhere((key, value) => value == mark && !ids.contains(key));
      if (isOff || next.length < count) next[id] = mark;
    }
    if (jsonEncode(next) != jsonEncode(all)) _write(next);
    return ids.intersection(next.keys.toSet());
  }

  /// Turns [decks] on or off. Returns `false`, and changes nothing, if the
  /// device has no room for it.
  bool turn(Iterable<SoloDeck> decks, {required bool isOn}) {
    final all = loadAll();
    for (final SoloDeck(:id, :deck, :isOwn) in decks) {
      isOn ? all.remove(id) : all[id] = isOwn ? _markOf(deck) : '';
    }
    return _write(all);
  }

  /// All decks that are off, by their ID, with what tells a deck of the player
  /// from others. Empty if this version cannot read it.
  Map<String, String> loadAll() {
    try {
      return decode(jsonDecode(_storage.read(_name) ?? '{}'));
      // Damaged, whatever is wrong with it.
      // ignore: avoid_catches_without_on_clauses
    } catch (_) {
      return {};
    }
  }

  /// Like [loadAll], without the decks of the player that are not among [decks],
  /// such as deleted ones.
  Map<String, String> loadKnown(List<SoloDeck> decks) {
    offAmong(decks);
    final ids = {for (final deck in decks) deck.id};
    return {
      for (final MapEntry(:key, :value) in loadAll().entries)
        if (value.isEmpty || ids.contains(key)) key: value,
    };
  }

  /// Turns off what was in [others], from [loadKnown], unless the player has
  /// chosen something among [decks] here. Returns `null` then, and otherwise
  /// whether there was room for it.
  bool? restore(Map<String, String> others, List<SoloDeck> decks) =>
      loadKnown(decks).isNotEmpty ? null : _write({...loadAll(), ...others});

  /// Whether all of [others] are off among [decks].
  bool covers(Map<String, String> others, List<SoloDeck> decks) {
    final here = loadKnown(decks);
    return others.entries.every(
      (other) =>
          here.containsKey(other.key) ||
          (other.value.isNotEmpty && here.containsValue(other.value)),
    );
  }

  /// Reads what [loadKnown] gave from [json]. Throws if it is something else.
  static Map<String, String> decode(Object? json) => {
    for (final MapEntry(:key, :value)
        in (json! as Map<String, Object?>).entries)
      key: value! as String,
  };

  bool _write(Map<String, String> all) {
    if (all.isEmpty) {
      _storage.remove(_name);
      return true;
    }
    return _storage.write(_name, jsonEncode(all));
  }

  /// A short text that is the same for two decks with one name and the same
  /// cards. The names of an account's decks do not stay on the device with it.
  static String _markOf(DeckList deck) {
    final copies = <String, int>{};
    for (final DeckEntry(:cardId, :count) in deck.mainDeck) {
      copies[cardId] = (copies[cardId] ?? 0) + count;
    }
    final cards = [
      for (final MapEntry(:key, :value) in copies.entries) '$value $key',
    ]..sort();
    var sum = 7;
    for (final unit in [deck.name, ...cards].join('\n').codeUnits) {
      // Stays exact in a browser, too.
      sum = (sum * 31 + unit) % 0x7FFFFFFF;
    }
    return '${deck.leaderId} $sum';
  }
}
