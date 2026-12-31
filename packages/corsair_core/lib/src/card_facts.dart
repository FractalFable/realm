import 'card_catalog.dart';

/// What is printed on [card] in small pieces, such as `type event`, `cost 3`,
/// `keyword rush`, or `onPlay draw self`.
///
/// Cards that do similar things share most of them, so a bot can tell what a
/// card does that it has never played with. They say nothing about whether that
/// is good.
Set<String> factsOf(CardDefinition card) => _known[card] ??= _read(card);

final Expando<Set<String>> _known = Expando();

Set<String> _read(CardDefinition card) {
  final facts = <String>{
    'type ${card.type.name}',
    for (final color in card.colors) 'color ${color.name}',
    if (card.cost case final cost?) 'cost $cost',
    if (card.power case final power?) 'power ${power ~/ 1000}',
    if (card.counter > 0) 'counter ${card.counter ~/ 1000}',
    for (final keyword in card.ownKeywords) 'keyword ${keyword.name}',
    for (final trait in card.traits) 'trait $trait',
  };
  for (final ability in card.abilities) {
    final json = ability.toJson();
    final trigger = '${json['trigger']}';
    facts.add(trigger);
    if (json['oncePerTurn'] == true) {
      facts.add('$trigger once');
    }
    if (json['energyRequired'] case final int count when count > 0) {
      facts.add('needs energy $count');
    }
    for (final cost in _mapsIn(json['costs'])) {
      facts.add('pays ${cost['kind']}');
    }
    for (final condition in _mapsIn(json['conditions'])) {
      facts.add('if ${condition['kind']}');
    }
    _readSteps(json['effects'], trigger, facts);
  }
  return facts;
}

/// [factsOf] of all cards in [catalog] that at least [cards] of them share.
// realm-allow-unused: the training of the bots uses it.
Set<String> commonFactsOf(CardCatalog catalog, {required int cards}) {
  final counts = <String, int>{};
  for (final card in catalog.manifest.cards) {
    for (final fact in factsOf(card)) {
      counts[fact] = (counts[fact] ?? 0) + 1;
    }
  }
  return {
    for (final MapEntry(key: fact, value: count) in counts.entries)
      if (count >= cards) fact,
  };
}

Iterable<Map<String, Object?>> _mapsIn(Object? json) => switch (json) {
  final List<Object?> items => items.whereType<Map<String, Object?>>(),
  _ => const [],
};

void _readSteps(Object? json, String trigger, Set<String> facts) {
  for (final step in _mapsIn(json)) {
    final kind = step['kind'];
    final target = step['target'];
    final whose = target is Map<String, Object?> ? ' ${target['owner']}' : '';
    final delta = switch (step['delta']) {
      final int delta when delta < 0 => ' less',
      int() => ' more',
      _ => '',
    };
    final what = '$kind$delta$whose';
    facts
      ..add(what)
      ..add('$trigger $what');
    if (step['delta'] case final int delta) {
      facts.add('$kind ${delta.abs() >= 1000 ? delta ~/ 1000 : delta}');
    }
    if (step['count'] case final int count) {
      facts.add('$kind $count');
    }
    if (step['keyword'] case final String keyword) {
      facts.add('gives $keyword$whose');
    }
    if (target is Map<String, Object?>) {
      for (final limit in const ['maxCost', 'maxBaseCost']) {
        if (target[limit] case final int most) {
          facts.add('$kind up to cost $most');
        }
      }
      for (final limit in const ['maxPower', 'maxBasePower']) {
        if (target[limit] case final int most) {
          facts.add('$kind up to power ${most ~/ 1000}');
        }
      }
      if (target['requiredTrait'] case final String trait) {
        facts.add('wants $trait');
      }
    }
    for (final condition in _mapsIn(step['conditions'])) {
      facts.add('if ${condition['kind']}');
    }
    _readSteps(step['effects'], trigger, facts);
    for (final option in _mapsIn(step['options'])) {
      _readSteps(option['effects'], trigger, facts);
    }
  }
}
