import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'json_fields.dart';

/// What a game calls its parts on screen. The defaults are the built-in words.
@immutable
class const GameWords({
  final String energy = 'Energy',
  final String leader = 'Leader',
  final String leaders = 'Leaders',
  final String character = 'Character',
  final String characters = 'Characters',
  final String event = 'Event',
  final String events = 'Events',
  final String stage = 'Stage',
  final String stages = 'Stages',
  final String life = 'Life',
  final String trash = 'Trash',
  final String counter = 'Counter',
  final String trigger = 'Trigger',
  final String triggers = 'Triggers',

  /// What happens to a Character that loses or is removed.
  final String knockedOut = 'KO',

  /// Names for keywords, for those that have another one than the built-in.
  final Map<CardKeyword, String> keywordNames = const {},
}) {
  /// Decodes the objects "words" and "keywordNames" of a rules file.
  ///
  /// A plural that is not there is the singular with an "s".
  factory GameWords.fromJson(JsonFields words, JsonFields keywordNames) {
    String word(String name, String otherwise) =>
        words.has(name) ? words.text(name).trim() : otherwise;
    const builtIn = GameWords();
    final leader = word('leader', builtIn.leader);
    final character = word('character', builtIn.character);
    final event = word('event', builtIn.event);
    final stage = word('stage', builtIn.stage);
    final trigger = word('trigger', builtIn.trigger);
    final result = GameWords(
      energy: word('energy', builtIn.energy),
      leader: leader,
      leaders: word('leaders', '${leader}s'),
      character: character,
      characters: word('characters', '${character}s'),
      event: event,
      events: word('events', '${event}s'),
      stage: stage,
      stages: word('stages', '${stage}s'),
      life: word('life', builtIn.life),
      trash: word('trash', builtIn.trash),
      counter: word('counter', builtIn.counter),
      trigger: trigger,
      triggers: word('triggers', '${trigger}s'),
      knockedOut: word('knockedOut', builtIn.knockedOut),
      keywordNames: Map.unmodifiable({
        for (final keyword in CardKeyword.values)
          if (keywordNames.has(keyword.name))
            keyword: keywordNames.text(keyword.name).trim(),
      }),
    );
    words.done();
    keywordNames.done();
    return result;
  }

  /// These words with another one for Energy.
  GameWords withEnergy(String energy) => energy == this.energy
      ? this
      : GameWords(
          energy: energy,
          leader: leader,
          leaders: leaders,
          character: character,
          characters: characters,
          event: event,
          events: events,
          stage: stage,
          stages: stages,
          life: life,
          trash: trash,
          counter: counter,
          trigger: trigger,
          triggers: triggers,
          knockedOut: knockedOut,
          keywordNames: keywordNames,
        );

  /// The name of [keyword].
  String keyword(CardKeyword keyword) =>
      keywordNames[keyword] ??
      switch (keyword) {
        .rush => 'Rush',
        .blocker => 'Blocker',
        .doubleAttack => 'Double Attack',
        .banish => 'Banish',
        .evasive => 'Evasive',
        .steadfast => 'Steadfast',
        .rushCharacters => 'Rush: Characters',
        .attacksActive => 'Attacks Active',
        .drawsAttacks => 'Draws Attacks',
        .battleProof => 'No K.O. in Battle',
        .effectProof => "Opponent Can't Remove",
        .koProof => 'No K.O. by Opponent Effects',
        .restProof => "Opponent Can't Rest",
        .cannotAttack => 'Cannot Attack',
        .cannotBlock => 'Cannot Block',
        .cannotBeRested => 'Cannot Be Rested',
        .staysRested => 'Stays Rested',
        .silenced => 'Silenced',
        .moreAttributes => 'Extra Attribute',
        .cheaperNextPlay => 'Cheaper Next Play',
        .playsRested => '$characters Arrive Rested',
        .noOnPlay => 'On Play Is Off',
        .takesNewEnergy => 'Takes New $energy',
        .notPlayedByEffects => 'Not Played by Effects',
        .paysToAttack => 'Trashes Cards to Attack',
        .energyStaysRested => '$energy Stays Rested',
        .givenAbility => 'Extra Ability',
      };

  /// The word for a card of this [type].
  String cardType(CardType type) => switch (type) {
    .leader => leader,
    .character => character,
    .event => event,
    .stage => stage,
  };

  /// [count] cards of this [type], in words.
  String countOf(int count, CardType type) =>
      '$count ${count == 1 ? cardType(type) : switch (type) {
              .leader => leaders,
              .character => characters,
              .event => events,
              .stage => stages,
            }}';

  /// Encodes the words that are not the built-in ones, for "words".
  Map<String, Object?> toJson() {
    final usual = {
      ...const GameWords()._all,
      'leaders': '${leader}s',
      'characters': '${character}s',
      'events': '${event}s',
      'stages': '${stage}s',
      'triggers': '${trigger}s',
    };
    return {
      for (final MapEntry(:key, :value) in _all.entries)
        if (value != usual[key]) key: value,
    };
  }

  Map<String, String> get _all => {
    'energy': energy,
    'leader': leader,
    'leaders': leaders,
    'character': character,
    'characters': characters,
    'event': event,
    'events': events,
    'stage': stage,
    'stages': stages,
    'life': life,
    'trash': trash,
    'counter': counter,
    'trigger': trigger,
    'triggers': triggers,
    'knockedOut': knockedOut,
  };
}
