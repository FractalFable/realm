part of '../ability.dart';

/// What is wrong with [json], an ability, in what it says about cards that
/// were chosen or paid before.
String? bindingProblem(Map<String, Object?> json) {
  final paying = [
    for (final cost in (json['costs'] as List<Object?>?) ?? const [])
      if ((cost! as Map<String, Object?>)['orMore'] == true)
        (cost as Map<String, Object?>)['kind'],
  ];
  final counts = _mentions(json, .paid);
  if (paying.length > 1 ||
      counts && (paying.isEmpty || paying.single == 'returnEnergy')) {
    return 'needs one cost with "orMore" that "paid" can count, and no other.';
  }
  final costs = [
    for (final cost in (json['costs'] as List<Object?>?) ?? const [])
      cost! as Map<String, Object?>,
  ];
  if (_mentionsPaidCards(costs) ||
      _mentionsPaidCards(json['conditions']) ||
      _mentionsPaidCards(json['effects']) && !_hasOneCostOfCards(costs)) {
    return 'can say "paid" and "namedAsPaid" only in its effects, and needs '
        'one cost of cards for that, which is also what "per" counts.';
  }
  if (_countsMovedTooEarly(json)) {
    return 'has no step before that could have "moved" cards.';
  }
  for (final (zone, kind) in const [
    ('life', 'revealTopLife'),
    ('deckTop', 'revealTopDeck'),
  ]) {
    if (_playsUnseen(json, zone, kind)) {
      return 'can play a card from "$zone" only right within "$kind", '
          'with "chosen".';
    }
  }
  return mentionsChosen(json)
      ? 'says "chosen" outside of "withTarget", "then", "revealTopLife", and '
            '"revealTopDeck".'
      : null;
}

/// Whether the player pays one of [costs] with cards, and chooses neither
/// cards nor how much for any other one: the engine binds the effects to the
/// first such choice.
bool _hasOneCostOfCards(List<Map<String, Object?>> costs) {
  final chosen = costs
      .where(
        (c) => _paysWithCards(c) || _choosesCards(c) || c['orMore'] == true,
      )
      .toList();
  return chosen.length == 1 && _paysWithCards(chosen.single);
}

/// Whether the player chooses cards for [cost] with which nothing is paid that
/// an effect could be about.
bool _choosesCards(Map<String, Object?> cost) =>
    cost['kind'] == 'modifyPower' || cost['orEnergy'] == true;

bool _paysWithCards(Map<String, Object?> cost) =>
    const {
      'trashFromHand', 'revealFromHand', 'moveCards', 'restCards', 'koCards', //
    }.contains(cost['kind']) &&
    cost['orEnergy'] != true &&
    switch (cost['target']) {
      {'zone': 'life' || 'deckTop'} => false,
      _ => true,
    };

/// Whether [json] has a filter with [TargetFilter.paid] or
/// [TargetFilter.namedAsPaid].
bool _mentionsPaidCards(Object? json) => switch (json) {
  final Map<String, Object?> map =>
    map['paid'] == true ||
        map['namedAsPaid'] == true ||
        map.values.any(_mentionsPaidCards),
  final List<Object?> list => list.any(_mentionsPaidCards),
  _ => false,
};

/// Whether [steps] are about the cards with which a cost was paid.
bool areAboutPaidCards(List<EffectStep> steps) =>
    steps.any((step) => _mentionsPaidCards(step.toJson()));

/// Whether [ability] asks for what was moved before anything can have been.
bool _countsMovedTooEarly(Map<String, Object?> ability) {
  var hasMoved = false;
  var damages = 0;
  bool isEarly(Object? json) {
    if (json is List<Object?>) {
      return json.any(isEarly);
    }
    if (json is! Map<String, Object?>) {
      return false;
    }
    // What comes at the end of the turn is a new ability.
    final isLater = LaterMoment.values.any((at) => at.name == json['kind']);
    // So is what the opponent does, and what follows that.
    final isOfOther = json['kind'] == 'opponentDoes';
    final before = hasMoved && isLater;
    final damagesBefore = damages;
    hasMoved &= !before && !isOfOther;
    if (json['of'] == Known.moved.name && !hasMoved ||
        json.values.any(isEarly)) {
      return true;
    }
    // The answer to a life trigger comes before what follows damage, also if
    // only one of several ways leads there.
    final isForked =
        json['kind'] == 'chooseOne' || json.containsKey('otherwise');
    damages += json['kind'] == 'dealDamage' ? 1 : 0;
    hasMoved =
        json['kind'] != 'dealDamage' &&
        !isOfOther &&
        !(isForked && damages > damagesBefore) &&
        (hasMoved || before);
    hasMoved |= const {
      'koTarget', 'koAll', 'bounceToHand', 'bottomDeck', 'moveCards', //
      'returnFromTrash', 'draw', 'drawThenTrash', 'trashTopLife',
      'trashLifeDownTo', 'discardDownTo',
    }.contains(json['kind']);
    return false;
  }

  return isEarly(ability['effects']) ||
      _mentions(ability['costs'], .moved) ||
      _mentions(ability['conditions'], .moved);
}

/// Whether [json] plays a card of the pile [zone] other than the one that a
/// step of [kind] shows.
bool _playsUnseen(
  Object? json,
  String zone,
  String kind, {
  bool isShown = false,
}) => switch (json) {
  final Map<String, Object?> map =>
    map['kind'] == 'playCard' &&
            (map['target'] as Map<String, Object?>?)?['zone'] == zone &&
            !isShown ||
        map.entries.any(
          (e) => _playsUnseen(
            e.value,
            zone,
            kind,
            isShown: _choosesAgain(map, e.key) ? map['kind'] == kind : isShown,
          ),
        ),
  final List<Object?> list => list.any(
    (item) => _playsUnseen(item, zone, kind, isShown: isShown),
  ),
  _ => false,
};

/// What is wrong with [json], an ability, in what it says about cards that fit
/// together. See [TargetFilter.isAboutAll].
String? togetherProblem(Map<String, Object?> json) =>
    _isAboutAllElsewhere(json, isOneChoice: json['trigger'] != 'continuous')
    ? 'can only say "differentNames", "maxTotalCost", or "maxTotalPower" of '
          'the cards that one choice of an effect takes, with "minTargets" 0 '
          'or 1. "matching" and "per" can count "differentNames", and a search '
          'that plays its cards can ask for them.'
    : null;

const _together = ['differentNames', 'maxTotalCost', 'maxTotalPower'];

bool _isAboutAllElsewhere(Object? json, {required bool isOneChoice}) {
  bool elsewhere(Object? value) =>
      _isAboutAllElsewhere(value, isOneChoice: isOneChoice);
  bool within(Object? filter) =>
      (filter! as Map<String, Object?>).values.any(elsewhere);
  return switch (json) {
    {'kind': 'matching', 'filter': final Map<String, Object?> filter} =>
      _together.skip(1).any(filter.containsKey) || within(filter),
    {'per': {'filter': final Map<String, Object?> filter}}
        when filter.containsKey('differentNames') =>
      _together.skip(1).any(filter.containsKey) ||
          within(filter) ||
          json.entries.any((e) => e.key != 'per' && elsewhere(e.value)),
    {
      'kind': 'searchDeck' || 'searchTopDeck',
      'to': 'play',
      'filter': final Map<String, Object?> filter,
    }
        when filter.containsKey('differentNames') =>
      _together.skip(1).any(filter.containsKey) ||
          within(filter) ||
          json.entries.any((e) => e.key != 'filter' && elsewhere(e.value)),
    {'kind': final String kind, 'target': final Object target}
        when isOneChoice &&
            json['duration'] != 'continuous' &&
            const {
              'koTarget', 'bounceToHand', 'bottomDeck', 'moveCards', //
              'playCard', 'restTarget', 'setActive', 'modifyPower',
              'modifyCost', 'grantKeyword', 'withTarget',
            }.contains(kind) &&
            json['allTargets'] != true &&
            json['orEnergy'] != true &&
            json['chosenBy'] == null &&
            (json['minTargets'] as int? ?? 0) <= 1 =>
      within(target) ||
          json.entries.any((e) => e.key != 'target' && elsewhere(e.value)),
    final Map<String, Object?> map =>
      _together.any(map.containsKey) ||
          map.entries.any(
            (e) => _isAboutAllElsewhere(
              e.value,
              isOneChoice: isOneChoice && e.key != 'costs',
            ),
          ),
    final List<Object?> list => list.any(elsewhere),
    _ => false,
  };
}

/// Whether [json], a step, has a filter with [TargetFilter.chosen].
bool mentionsChosen(Object? json) => switch (json) {
  final Map<String, Object?> map =>
    map['chosen'] == true ||
        map['notChosen'] == true ||
        map['otherColorThanChosen'] == true ||
        map['of'] == Known.chosenCost.name ||
        map.entries.any(
          (e) => !_choosesAgain(map, e.key) && mentionsChosen(e.value),
        ),
  final List<Object?> list => list.any(mentionsChosen),
  _ => false,
};

/// [steps] with the cards [ids] wherever a filter says [TargetFilter.chosen] or
/// the opposite, and what they [cost] together or which [colors] they have where
/// that counts.
List<EffectStep> withChosen(
  List<EffectStep> steps,
  List<String> ids, {
  required int cost,
  required Set<CardColor> colors,
}) {
  if (ids.isEmpty) {
    return const [];
  }
  Map<String, Object?> bound(Map<String, Object?> json) => {
    for (final MapEntry(:key, :value) in json.entries)
      if (value != true)
        key: value
      else
        ...switch (key) {
          'chosen' => {'chosenIds': ids},
          'notChosen' => {'excludedIds': ids},
          'otherColorThanChosen' => {
            'withoutColors': [for (final color in colors) color.name],
          },
          _ => {key: value},
        },
  };
  return [
    for (final step in steps)
      _rewritten(
        step,
        (json) => json['of'] == Known.chosenCost.name
            ? _times(json, cost)
            : bound(json),
        isInner: _choosesAgain,
      ),
  ];
}

/// [steps] without the card [id], which is no longer the one that was chosen.
List<EffectStep> withoutChosen(List<EffectStep> steps, String id) => [
  for (final step in steps)
    if (_hasChosen(step.toJson(), id))
      _rewritten(
        step,
        (json) => switch (json['chosenIds']) {
          final List<Object?> ids => {
            ...json,
            'chosenIds': [
              for (final other in ids)
                if (other != id) other,
            ],
          },
          _ => json,
        },
      )
    else
      step,
];

bool _hasChosen(Object? json, String id) => switch (json) {
  final Map<String, Object?> map =>
    ((map['chosenIds'] as List<Object?>?)?.contains(id) ?? false) ||
        map.values.any((value) => _hasChosen(value, id)),
  final List<Object?> list => list.any((item) => _hasChosen(item, id)),
  _ => false,
};

/// [steps] once a cost was paid with [count] cards: those with [ids] and
/// [names], if they are cards at all.
List<EffectStep> withPaid(
  List<EffectStep> steps,
  int count, {
  List<String> ids = const [],
  Iterable<String> names = const [],
}) => [
  for (final step in steps)
    // The engine's own steps have parts that are not in their JSON.
    if (_mentions(step.toJson(), .paid) || _mentionsPaidCards(step.toJson()))
      _rewritten(
        step,
        (json) => json['of'] == Known.paid.name
            ? _times(json, count)
            : {
                for (final MapEntry(:key, :value) in json.entries)
                  if (key == 'paid' && value == true)
                    'chosenIds': ids
                  else if (key == 'namedAsPaid' && value == true)
                    // Without names, any name would fit.
                    ...names.isEmpty
                        ? {'chosenIds': const <String>[]}
                        : {'names': names.toList()}
                  else
                    key: value,
              },
      )
    else
      step,
];

/// [per], the JSON of a [Per], once it is known that there are [count].
Map<String, Object?> _times(Map<String, Object?> per, int count) => {
  'times': count ~/ ((per['every'] as int?) ?? 1),
};

bool _mentions(Object? json, Known known) => switch (json) {
  final Map<String, Object?> map =>
    map['of'] == known.name ||
        map.values.any((value) => _mentions(value, known)),
  final List<Object?> list => list.any((item) => _mentions(item, known)),
  _ => false,
};

/// Whether [json], an ability, has a filter with [TargetFilter.triggerCard].
bool mentionsTriggerCard(Object? json) => switch (json) {
  final Map<String, Object?> map =>
    map['triggerCard'] == true || map.values.any(mentionsTriggerCard),
  final List<Object?> list => list.any(mentionsTriggerCard),
  _ => false,
};

/// Whether what is under [key] of a step is about other cards than the step.
bool _choosesAgain(Map<String, Object?> step, String key) =>
    const {
          'withTarget', 'revealTopLife', 'revealTopDeck', //
        }.contains(step['kind']) &&
        key == 'effects' ||
    step['kind'] == 'playCard' && key == 'then';

EffectStep _rewritten(
  EffectStep step,
  Map<String, Object?> Function(Map<String, Object?> json) change, {
  bool Function(Map<String, Object?> step, String key)? isInner,
}) => switch (_bound(step.toJson(), change, isInner: isInner)) {
  final Map<String, Object?> json => EffectStep.fromJson(json),
  _ => step,
};

/// [json] with [change] made to every object in it.
Object? _bound(
  Object? json,
  Map<String, Object?> Function(Map<String, Object?> json) change, {
  bool Function(Map<String, Object?> step, String key)? isInner,
}) => switch (json) {
  final Map<String, Object?> map => change({
    for (final MapEntry(:key, :value) in map.entries)
      key: isInner?.call(map, key) ?? false
          ? value
          : _bound(value, change, isInner: isInner),
  }),
  final List<Object?> list => [
    for (final item in list) _bound(item, change, isInner: isInner),
  ],
  _ => json,
};
