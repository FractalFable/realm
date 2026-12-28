import 'package:meta/meta.dart';

import 'card_catalog.dart';

/// How well cards go together with the idea of a deck, judged only by what is
/// printed on them: which traits and names their effects ask for, and which
/// cards have those.
///
/// It is a guess that needs no match. Use it to try the likely cards first.
@immutable
class CardFit {
  /// [idea] are the cards that the deck is about, such as its Leader.
  factory CardFit(Iterable<CardDefinition> idea) {
    final cards = {for (final card in idea) card.baseCardId: card}.values;
    return CardFit._(
      List.unmodifiable(cards),
      List.unmodifiable([for (final card in cards) _Wants.of(card)]),
    );
  }

  const CardFit._(this._idea, this._wants);

  final List<CardDefinition> _idea;
  final List<_Wants> _wants;

  /// From 0, for a card that has nothing to do with the idea, to 1.
  double of(CardDefinition card) {
    final wants = _Wants.of(card);
    var links = 0;
    for (final (i, other) in _idea.indexed) {
      if (_wants[i].fits(card)) {
        links++;
      }
      if (wants.fits(other)) {
        links++;
      }
    }
    // The first link says the most.
    return links / (links + 1);
  }
}

/// The traits and names that the effects of a card ask for on its own side.
class _Wants {
  _Wants._();

  factory _Wants.of(CardDefinition card) =>
      _known[card] ??= _Wants._()
        .._read([for (final ability in card.abilities) ability.toJson()]);

  static final Expando<_Wants> _known = Expando();

  final Set<String> _traits = {};
  final Set<String> _partsOfTraits = {};
  final Set<String> _names = {};

  void _read(Object? json) {
    switch (json) {
      case final List<Object?> items:
        items.forEach(_read);
      case final Map<String, Object?> fields:
        if (fields['owner'] == 'opponent') {
          return;
        }
        for (final MapEntry(:key, :value) in fields.entries) {
          switch ((key, value)) {
            case ('requiredTrait' || 'trait', final String trait):
              _traits.add(trait);
            case ('anyTraits', final List<Object?> traits):
              _traits.addAll(traits.whereType());
            case ('traitContains', final String part):
              _partsOfTraits.add(part);
            case ('names', final List<Object?> names):
              _names.addAll(names.whereType());
            default:
              _read(value);
          }
        }
    }
  }

  bool fits(CardDefinition card) =>
      card.names.any(_names.contains) ||
      card.traits.any(
        (trait) =>
            _traits.contains(trait) || _partsOfTraits.any(trait.contains),
      );
}
