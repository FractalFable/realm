import 'dart:convert';
import 'dart:math';

import 'package:meta/meta.dart';

import 'ability.dart';
import 'game_words.dart';
import 'json_fields.dart';

part 'built_in_rules.dart';

/// Where a phase leads when the turn or the attack is over.
const finishPhase = 'finish';

/// Something that happens by itself in a phase.
enum RulesStepKind {
  /// Turns the active player's rested cards back to active.
  readyCards,

  /// Brings the active player's attached and rested Energy back as active.
  returnEnergy,

  /// The active player draws `count` cards.
  draw,

  /// The active player gets `count` Energy.
  gainEnergy,

  /// The active player trashes cards until `count` are left in hand.
  discardDownTo,

  /// Resolves the abilities with this `trigger`. During an attack, those of
  /// the attacker, or of the defender's board for
  /// [AbilityTrigger.onOpponentAttack]; otherwise those of the active player's
  /// board, or of the other one for [AbilityTrigger.endOfOpponentTurn].
  trigger,

  /// Compares both sides of the attack and applies the result.
  dealDamage,
}

/// Something that a player may do in a phase.
enum RulesAction {
  /// Play a card from hand.
  play,

  /// Attach Energy to a card.
  attach,

  /// Use an [AbilityTrigger.activateMain] ability.
  activate,

  /// Declare an attack.
  attack,

  /// During an attack: the defender turns it to a blocker.
  block,

  /// During an attack: the defender uses counters from hand.
  counter;

  /// Whether this belongs to an attack, and not to a turn.
  bool get isForDefender => this == .block || this == .counter;
}

/// One automatic step of a [RulesPhase].
@immutable
class const RulesStep({
  required final RulesStepKind kind,
  final int count = 1,
  final AbilityTrigger? trigger,

  /// All must hold for the active player, or the step is skipped.
  final List<AbilityCondition> when = const [],
}) {
  /// Decodes a [RulesStep] of a turn, or of an attack if [inAttack].
  factory RulesStep.fromJson(
    Object? json,
    String where, {
    required bool inAttack,
  }) {
    final fields = JsonFields(json, 'a step of $where');
    final kind = fields.choice('do', RulesStepKind.values);
    final trigger = kind == .trigger
        ? fields.choice('trigger', AbilityTrigger.values)
        : null;
    final fits = switch (kind) {
      .trigger => switch (trigger!) {
        .whenAttacking || .onOpponentAttack => inAttack,
        .yourTurnAura || .endOfTurn || .endOfOpponentTurn => !inAttack,
        _ => fields.refuse('trigger', 'cannot be set off by a phase.'),
      },
      .dealDamage => inAttack,
      .readyCards ||
      .returnEnergy ||
      .draw ||
      .gainEnergy ||
      .discardDownTo => !inAttack,
    };
    if (!fits) {
      fields.refuse(
        kind == .trigger ? 'trigger' : 'do',
        'does not belong in ${inAttack ? 'an attack' : 'a turn'}.',
      );
    }
    final step = RulesStep(
      kind: kind,
      trigger: trigger,
      count: switch (kind) {
        .draw || .gainEnergy => fields.number('count', min: 1),
        .discardDownTo => fields.number('count', min: 0),
        _ => 1,
      },
      when: _conditions(fields),
    );
    fields.done();
    return step;
  }

  /// Encodes this step to JSON.
  Map<String, Object?> toJson() => {
    'do': kind.name,
    if (kind == .draw || kind == .gainEnergy || kind == .discardDownTo)
      'count': count,
    if (trigger != null) 'trigger': trigger!.name,
    if (when.isNotEmpty) 'when': [for (final c in when) c.toJson()],
  };
}

/// A way out of a [RulesPhase]. The first one whose conditions hold is taken.
@immutable
class const PhaseExit({
  required final String to,
  final List<AbilityCondition> when = const [],
}) {
  /// Encodes this exit to JSON.
  Map<String, Object?> toJson() => {
    'to': to,
    if (when.isNotEmpty) 'when': [for (final c in when) c.toJson()],
  };
}

/// A state of the machine that a turn or an attack is.
///
/// Its [auto] steps run first, in order. Then, if there are any [actions], the
/// player chooses among them until they pass. Then an exit is taken.
@immutable
class const RulesPhase({
  required final String id,
  required final String name,
  required final List<PhaseExit> exits,
  final List<RulesStep> auto = const [],
  final Set<RulesAction> actions = const {},
}) {
  /// Encodes this phase to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    if (auto.isNotEmpty) 'auto': [for (final step in auto) step.toJson()],
    if (actions.isNotEmpty) 'actions': [for (final a in actions) a.name],
    'next': exits.length == 1 && exits.single.when.isEmpty
        ? exits.single.to
        : [for (final exit in exits) exit.toJson()],
  };
}

/// The phases of a turn, or of an attack, and how they follow each other.
@immutable
class const PhaseGraph({
  required final String start,
  required final Map<String, RulesPhase> phases,
}) {
  /// Decodes a graph and refuses one in which a match could get stuck.
  factory PhaseGraph.fromJson(JsonFields fields, {required bool inAttack}) {
    final phases = <String, RulesPhase>{};
    final all = fields.object('phases');
    for (final id in all.names) {
      final phase = all.object(id);
      final next = phase['next'];
      final exits = switch (next) {
        final String to => [PhaseExit(to: to)],
        final List<Object?> list => [
          for (final item in list) _exit(item, phase.where),
        ],
        _ => phase.refuse('next', 'must be a phase or a list of exits.'),
      };
      if (exits.isEmpty || exits.last.when.isNotEmpty) {
        phase.refuse('next', 'needs a last exit without "when".');
      }
      final actions = {
        for (final name in phase.texts('actions'))
          RulesAction.values.asNameMap()[name] ??
              phase.refuse('actions', 'has "$name", which is not known.'),
      };
      if (actions.any((a) => a.isForDefender != inAttack) ||
          inAttack && actions.length > 1) {
        phase.refuse(
          'actions',
          inAttack
              ? 'may only have "block" or "counter" in an attack.'
              : 'may not have "block" or "counter" outside an attack.',
        );
      }
      phases[id] = RulesPhase(
        id: id,
        name: phase.optionalText('name') ?? id,
        exits: List.unmodifiable(exits),
        auto: List.unmodifiable([
          for (final step in phase.list('auto'))
            RulesStep.fromJson(step, phase.where, inAttack: inAttack),
        ]),
        actions: Set.unmodifiable(actions),
      );
      phase.done();
    }
    final graph = PhaseGraph(
      start: fields.text('start'),
      phases: Map.unmodifiable(phases),
    );
    fields.done();
    if (graph._problem(needsPlayer: !inAttack) case final problem?) {
      throw ArgumentError.value(graph.start, fields.where, problem);
    }
    return graph;
  }

  static PhaseExit _exit(Object? json, String where) {
    final fields = JsonFields(json, 'an exit of $where');
    final exit = PhaseExit(to: fields.text('to'), when: _conditions(fields));
    fields.done();
    return exit;
  }

  /// Why a match could get stuck, or `null`.
  String? _problem({required bool needsPlayer}) {
    if (phases.containsKey(finishPhase)) {
      return 'No phase may be called "$finishPhase", which means the end.';
    }
    if (!phases.containsKey(start)) {
      return 'There is no phase "$start" to start with.';
    }
    for (final phase in phases.values) {
      for (final exit in phase.exits) {
        if (exit.to != finishPhase && !phases.containsKey(exit.to)) {
          return 'Phase "${phase.id}" leads to "${exit.to}", which is not there.';
        }
      }
    }
    for (final phase in phases.values) {
      // The conditions of other exits may never hold, or always.
      final seen = <String>{};
      for (var at = phase.id; at != finishPhase;) {
        if (!seen.add(at)) {
          return 'Phase "${phase.id}" never leads to "$finishPhase" if no '
              '"when" on the way holds.';
        }
        at = phases[at]!.exits.last.to;
      }
      if (_leadsByItself(from: phase.id, to: phase.id)) {
        return 'Phase "${phase.id}" leads back to itself without a player '
            'doing anything.';
      }
    }
    if (needsPlayer && _leadsByItself(from: start, to: finishPhase)) {
      return 'A turn could end without its player doing anything.';
    }
    return null;
  }

  /// Whether the turn is over when its player ends [phase], because they can do
  /// nothing in the phases that follow.
  bool isLastToAct(RulesPhase phase) {
    final seen = <String>{};
    final open = [for (final exit in phase.exits) exit.to];
    while (open.isNotEmpty) {
      final next = phases[open.removeLast()];
      if (next == null || !seen.add(next.id)) {
        continue;
      }
      if (next.actions.isNotEmpty) {
        return false;
      }
      open.addAll([for (final exit in next.exits) exit.to]);
    }
    return true;
  }

  /// Whether the way from phase [from] to [to] can go only through phases in
  /// which no player acts. A block is skipped if nobody can, so it counts.
  bool _leadsByItself({required String from, required String to}) {
    final seen = <String>{};
    final open = [from];
    while (open.isNotEmpty) {
      final phase = phases[open.removeLast()];
      if (phase == null || phase.actions.any((action) => action != .block)) {
        continue;
      }
      for (final exit in phase.exits) {
        if (exit.to == to) {
          return true;
        }
        if (seen.add(exit.to)) {
          open.add(exit.to);
        }
      }
    }
    return false;
  }

  /// Encodes this graph to JSON.
  Map<String, Object?> toJson() => {
    'start': start,
    'phases': {for (final p in phases.values) p.id: p.toJson()},
  };
}

/// When a player without Life loses.
enum LifeLoss {
  /// Only with one more hit.
  nextHit,

  /// At once.
  atZero,
}

/// What happens when a Character is played onto a full board.
enum FullBoard {
  /// Its player trashes another one for it.
  replace,

  /// It cannot be played.
  refuse,
}

/// What an attack may aim at.
enum AttackTarget { leader, restedCharacters, activeCharacters }

/// How a match between two players goes: a text file that the engine runs.
///
/// A match has two players. Each has a Leader, and plays Characters, Events,
/// and Stages, for Energy.
@immutable
class GameRules {
  const GameRules._({
    required this.id,
    required this.name,
    required this.minDeckSize,
    required this.maxDeckSize,
    required this.copies,
    required this.leaderColors,
    required this.openingHand,
    required this.extraCardsForSecond,
    required this.canMulligan,
    required this.choosesTurnOrder,
    required this.maxEnergy,
    required this.attachedPower,
    required this.attachedPowerAlways,
    required this.maxCharacters,
    required this.fullBoard,
    required this.lifeAmount,
    required this.lifeLoss,
    required this.emptyDeck,
    required this.firstAttackTurn,
    required this.attackTargets,
    required this.attacksWhenPlayed,
    required this.tieHits,
    required this.weakerAttackerFalls,
    required this.takesOnlyTarget,
    required this.turn,
    required this.attack,
    required this.words,
  });

  /// Decodes rules, and refuses what this version does not know.
  ///
  /// Throws an [ArgumentError] that says what is wrong.
  factory GameRules.fromJson(Object? json) {
    final fields = JsonFields(json, 'the rules');
    if (fields.number('format') != 1) {
      fields.refuse('format', 'must be 1, the only one that this version has.');
    }
    final deck = fields.object('deck');
    final setup = fields.object('setup');
    final energy = fields.object('energy');
    final board = fields.object('board');
    final life = fields.object('life');
    final combat = fields.object('combat');
    final choices = fields.object('choices');
    final minSize = deck.number('minSize', min: 1);
    final rules = GameRules._(
      id: fields.text('id'),
      name: fields.text('name'),
      minDeckSize: minSize,
      maxDeckSize: deck.optionalNumber('maxSize', min: minSize) ?? minSize,
      copies: deck.number('copies', min: 1),
      leaderColors: deck.flag('leaderColors'),
      openingHand: setup.number('hand', min: 0),
      extraCardsForSecond: setup.optionalNumber('extraForSecond', min: 0) ?? 0,
      canMulligan: setup.flag('mulligan'),
      choosesTurnOrder: setup.flag('chooseTurnOrder'),
      maxEnergy: energy.number('max', min: 0),
      attachedPower: energy.optionalNumber('attachedPower', min: 0) ?? 0,
      attachedPowerAlways: energy.flag('attachedPowerAlways'),
      maxCharacters: board.number('characters', min: 1),
      fullBoard: board.choice('whenFull', FullBoard.values),
      lifeAmount: life.optionalNumber('amount', min: 1),
      lifeLoss: life.choice('lose', LifeLoss.values),
      emptyDeck: deck.choice('empty', EmptyDeck.values),
      firstAttackTurn: combat.optionalNumber('firstTurn', min: 1) ?? 1,
      attackTargets: Set.unmodifiable({
        for (final name in combat.texts('targets'))
          AttackTarget.values.asNameMap()[name] ??
              combat.refuse('targets', 'has "$name", which is not known.'),
      }),
      attacksWhenPlayed: combat.flag('whenPlayed'),
      tieHits: combat.flag('tieHits'),
      weakerAttackerFalls: combat.flag('weakerAttackerFalls'),
      takesOnlyTarget: choices.flag('takeOnlyTarget'),
      turn: PhaseGraph.fromJson(fields.object('turn'), inAttack: false),
      attack: PhaseGraph.fromJson(fields.object('attack'), inAttack: true),
      words: GameWords.fromJson(
        fields.object('words'),
        fields.object('keywordNames'),
      ),
    );
    final dealt =
        rules.openingHand + rules.extraCardsForSecond + (rules.lifeAmount ?? 0);
    // Some rules make a player lose as soon as the deck is empty.
    if (dealt >= rules.minDeckSize) {
      deck.refuse(
        'minSize',
        'is not enough: a player gets $dealt cards before the first turn.',
      );
    }
    if (rules.attackTargets.isEmpty) {
      combat.refuse('targets', 'is missing.');
    }
    for (final part in [
      deck,
      setup,
      energy,
      board,
      life,
      combat,
      choices,
      fields,
    ]) {
      part.done();
    }
    return rules;
  }

  /// The neutral game that comes with the app.
  static final GameRules builtIn = GameRules.fromJson(
    jsonDecode(builtInRulesJson),
  );

  final String id;
  final String name;

  final int minDeckSize;
  final int maxDeckSize;

  /// The most cards that a player whose Leader has [leaderLife] gets from the
  /// deck before the first turn.
  int dealt(int leaderLife) =>
      openingHand + extraCardsForSecond + (lifeAmount ?? leaderLife);

  /// How many copies of a card a deck may have, unless a list says less.
  final int copies;

  /// Whether a deck may only have cards in its Leader's colors.
  final bool leaderColors;

  final int openingHand;
  final int extraCardsForSecond;
  final bool canMulligan;

  /// Whether the player who wins the roll chooses. If not, they go first.
  final bool choosesTurnOrder;

  /// All Energy that a player can ever have.
  final int maxEnergy;

  /// How much Energy a turn brings, from the one on that brings the most.
  int get energyEachTurn => [
    for (final phase in turn.phases.values)
      for (final step in phase.auto)
        if (step.kind == .gainEnergy) step.count,
  ].fold(0, max);

  /// These rules, but with [more] Energy in every turn that brings the most.
  GameRules withMoreEnergy(int more) {
    if (more == 0) {
      return this;
    }
    final most = energyEachTurn;
    return GameRules.fromJson({
      ...toJson(),
      'turn': PhaseGraph(
        start: turn.start,
        phases: {
          for (final phase in turn.phases.values)
            phase.id: RulesPhase(
              id: phase.id,
              name: phase.name,
              exits: phase.exits,
              actions: phase.actions,
              auto: [
                for (final step in phase.auto)
                  if (step.kind == .gainEnergy && step.count == most)
                    RulesStep(
                      kind: step.kind,
                      count: most + more,
                      when: step.when,
                    )
                  else
                    step,
              ],
            ),
        },
      ).toJson(),
    });
  }

  /// Power that each attached Energy gives.
  final int attachedPower;

  /// Whether it also gives it during the opponent's turn.
  final bool attachedPowerAlways;

  final int maxCharacters;
  final FullBoard fullBoard;

  /// Life at the start, or `null` for the number on the Leader.
  final int? lifeAmount;
  final LifeLoss lifeLoss;
  final EmptyDeck emptyDeck;

  /// The first turn of the match, counting both players' turns, with attacks.
  final int firstAttackTurn;
  final Set<AttackTarget> attackTargets;

  /// Whether Characters may attack in the turn in which they are played.
  final bool attacksWhenPlayed;

  /// Whether an attack with the same power as its target hits.
  final bool tieHits;

  /// Whether an attacking Character falls if a Character stops it, or if both
  /// have the same power.
  final bool weakerAttackerFalls;

  /// Whether an effect on up to one card takes the only one that fits without
  /// asking. If not, the player may always choose none.
  final bool takesOnlyTarget;

  final PhaseGraph turn;
  final PhaseGraph attack;

  /// What the game calls its parts. Screens use `CardCatalog.words`, in which
  /// the pack may have another word for Energy.
  final GameWords words;

  /// The size of a deck to show on screen: one number, or the range.
  String get deckSizeLabel =>
      minDeckSize == maxDeckSize ? '$minDeckSize' : '$minDeckSize–$maxDeckSize';

  /// Whether [action] is possible in any phase of a turn or an attack.
  bool uses(RulesAction action) => [
    ...turn.phases.values,
    ...attack.phases.values,
  ].any((phase) => phase.actions.contains(action));

  /// Encodes these rules to JSON.
  Map<String, Object?> toJson() => {
    'format': 1,
    'id': id,
    'name': name,
    'deck': {
      'minSize': minDeckSize,
      if (maxDeckSize != minDeckSize) 'maxSize': maxDeckSize,
      'copies': copies,
      if (leaderColors) 'leaderColors': true,
      'empty': emptyDeck.name,
    },
    'setup': {
      'hand': openingHand,
      if (extraCardsForSecond > 0) 'extraForSecond': extraCardsForSecond,
      if (canMulligan) 'mulligan': true,
      if (choosesTurnOrder) 'chooseTurnOrder': true,
    },
    'energy': {
      'max': maxEnergy,
      if (attachedPower > 0) 'attachedPower': attachedPower,
      if (attachedPowerAlways) 'attachedPowerAlways': true,
    },
    'board': {'characters': maxCharacters, 'whenFull': fullBoard.name},
    'life': {
      if (lifeAmount != null) 'amount': lifeAmount,
      'lose': lifeLoss.name,
    },
    'combat': {
      if (firstAttackTurn > 1) 'firstTurn': firstAttackTurn,
      'targets': [for (final t in attackTargets) t.name],
      if (attacksWhenPlayed) 'whenPlayed': true,
      if (tieHits) 'tieHits': true,
      if (weakerAttackerFalls) 'weakerAttackerFalls': true,
    },
    if (takesOnlyTarget) 'choices': {'takeOnlyTarget': true},
    'turn': turn.toJson(),
    'attack': attack.toJson(),
    if (words.toJson() case final json when json.isNotEmpty) 'words': json,
    if (words.keywordNames.isNotEmpty)
      'keywordNames': {
        for (final MapEntry(:key, :value) in words.keywordNames.entries)
          key.name: value,
      },
  };
}

List<AbilityCondition> _conditions(JsonFields fields) => List.unmodifiable([
  for (final json in fields.list('when'))
    readStrictly(
      json,
      'a condition of ${fields.where}',
      AbilityCondition.fromJson,
    ),
]);
