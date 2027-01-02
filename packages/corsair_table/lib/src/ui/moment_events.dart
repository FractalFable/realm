import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/foundation.dart';

import '../table_changes.dart';

/// A card to which something happened in a [TableMoment].
class const MomentHit({
  required final PlayerSeat seat,
  required final CardInstance card,
  required final int power,

  /// How it is now, or `null` if it is gone.
  final CardInstance? after,
  final int? powerAfter,

  /// Where it went.
  final TablePlace? goesTo,
  final bool isKnockedOut = false,

  /// What happened to it, in a few words.
  final String? label,
  final bool isGood = false,
});

/// Something that a card did, with all that belongs to it.
class const TableMoment({
  required final CardMoment moment,

  /// Whose card did it.
  required final PlayerSeat seat,

  /// The card that did it, if it can be seen and is not among [hits].
  final CardInstance? card,
  final List<MomentHit> hits = const [],

  /// The card whose power does it, if that is not [card].
  final CardInstance? by,

  /// Where [card] comes from, for a block, the card that it protects, and for an
  /// attack, the card that attacks.
  final TablePlace? from,

  /// Where [card] goes.
  final TablePlace? to,

  /// What is said about it in large letters.
  final String word = '',

  /// How much Energy the card of [hits] got.
  final int energy = 0,

  /// Those that are a part of this and need not be shown once more.
  final Set<TableEffect> shows = const {},

  /// Whether it is from after the start of a new turn.
  final bool isInNewTurn = false,
}) {
  /// Whether it is what a player does in a battle, and not what comes of it.
  bool get isCause => switch (moment) {
    .block || .counter || .life => true,
    .knockOut => shows.any((effect) => effect is AttackEnded),
    .play || .effect || .event || .energy => false,
  };
}

const _uses = {'abilityTriggered', 'abilityActivated'};

/// The entries that [after] has more than [before].
List<GameLogEntry> _newsBetween(
  ProjectedGameState before,
  ProjectedGameState after,
) => [
  for (final entry in after.log)
    if (entry.sequence > before.sequence) entry,
];

/// The cards that players used between [before] and [after], and those that made
/// room for them, without what the last effect did with cards.
Set<String> usedBetween(ProjectedGameState before, ProjectedGameState after) {
  final news = _newsBetween(before, after);
  final effect = news.lastIndexWhere((entry) => _uses.contains(entry.type));
  return {
    for (final entry in effect < 0 ? news : news.take(effect))
      if (const {
        'cardPlayed', 'counterPlayed', 'counterEventPlayed', //
      }.contains(entry.type)) ...[
        ?entry.sourceInstanceId,
        ...entry.targetInstanceIds,
      ],
  };
}

/// Whether the effects between [before] and [after] change the numbers of cards
/// before they play any.
bool givesFirst(
  ProjectedGameState before,
  ProjectedGameState after,
  CardCatalog catalog,
) => _comesFirst(before, after, catalog, _changesNumbers);

bool _changesNumbers(EffectStep step) => switch (step) {
  ModifyPowerEffect() ||
  ModifyCostEffect() ||
  SetBasePowerEffect() ||
  SwapBasePowerEffect() ||
  GrantKeywordEffect() ||
  ForbidEffect() ||
  AttachEnergyEffect() ||
  AttachRestedEnergyEffect() => true,
  _ => false,
};

/// Whether the effects between [before] and [after] have a step that [isOne]
/// before they play a card.
bool _comesFirst(
  ProjectedGameState before,
  ProjectedGameState after,
  CardCatalog catalog,
  bool Function(EffectStep step) isOne,
) {
  bool isUse(GameLogEntry entry) => _uses.contains(entry.type);
  final entries = [
    // One that goes on after an answer.
    if (before.pendingPrompt != null) ?before.log.where(isUse).lastOrNull,
    ..._newsBetween(before, after).where(isUse),
  ];
  for (final entry in entries) {
    final ability = [
      for (final card in catalog.manifest.cards)
        if (entry.message.contains('(${card.id})'))
          for (final ability in card.abilities)
            if (ability.id == entry.abilityId) ability,
    ].firstOrNull;
    if (ability == null) continue;
    for (final step in CardDefinition.allSteps(ability.effects)) {
      if (step is PlayCardEffect ||
          step is PlayFromTrashEffect ||
          step is SearchTopDeckEffect && step.play) {
        return false;
      }
      if (isOne(step)) return true;
    }
  }
  return false;
}

/// The cards that were played between [before] and [after] before any effect.
Set<String> playedFirst(ProjectedGameState before, ProjectedGameState after) =>
    before.pendingPrompt != null
    ? const {}
    : {
        for (final entry in _newsBetween(
          before,
          after,
        ).takeWhile((entry) => !_uses.contains(entry.type)))
          if (entry.type == 'cardPlayed') ?entry.sourceInstanceId,
      };

/// Whether the card [id] has got Energy by hand, and not from an effect.
bool gotEnergyByHand(
  ProjectedGameState before,
  ProjectedGameState after,
  String id,
) {
  int? energyIn(ProjectedGameState state) =>
      state.findInPlay(id)?.$2.attachedEnergy;
  if ((energyIn(after) ?? 0) <= (energyIn(before) ?? 0)) return false;
  final news = _newsBetween(before, after);
  final ofEffects = before.pendingPrompt != null
      ? news
      : news.skipWhile((entry) => !_uses.contains(entry.type));
  return !ofEffects.any(
    (entry) =>
        entry.type == 'energyAttached' && entry.targetInstanceIds.contains(id),
  );
}

/// What cards did between [before] and [after], in the order to show it. Leaves
/// out what the player wants to see [MomentStyle.plain], but an effect names all
/// that it did, also a knockout.
List<TableMoment> momentsBetween(
  ProjectedGameState before,
  ProjectedGameState after, {
  required List<TableEffect> effects,
  required CardCatalog catalog,
  required MomentStyle Function(CardMoment moment) styleOf,
}) => _Reader(before, after, effects, catalog, styleOf).read();

class _Reader(
  final ProjectedGameState before,
  final ProjectedGameState after,
  final List<TableEffect> effects,
  final CardCatalog catalog,
  final MomentStyle Function(CardMoment moment) styleOf,
) {
  final _moments = <TableMoment>[];

  /// The cards of which it has been said what happened to them.
  final _told = <String>{};

  late final List<GameLogEntry> _news = _newsBetween(before, after);
  late final Set<String> _knockedOut = {
    for (final entry in _news)
      if (entry.type == 'characterKo') ...entry.targetInstanceIds,
  };
  late final Iterable<CardMoved> _moves = effects.whereType();

  bool _isShown(CardMoment moment) => styleOf(moment) != .plain;

  List<TableMoment> read() {
    _readBlock();
    _readCounter();
    _readAttack();
    final causes = _moments.length;
    _readEnergy();
    _readPlays();
    final own = _moments.length;
    _readEffects();
    // The name of an effect comes before the cards that it plays, and before the
    // Energy that it gives.
    if (_moments.length > own) {
      final done = _moments.sublist(causes, own).where(_isOfEffect).toList();
      _moments.removeWhere(done.contains);
      bool isPlay(TableMoment moment) => moment.moment == .play;
      // What moves without a style comes after all shows, so what follows it
      // would be too early in one. The table tells that.
      final isPlain = _playsPlainly;
      final [name, ...rest] = isPlain || done.any(isPlay)
          ? _inParts(_moments.last)
          : [_moments.last];
      _moments.last = name;
      if (givesFirst(before, after, catalog)) {
        _moments.addAll(done);
      } else {
        _moments.addAll(done.where(isPlay));
        if (!isPlain) {
          _moments.addAll(done.where((moment) => !isPlay(moment)));
        }
      }
      if (isPlain || !_isShown(.effect)) {
        for (final part in rest) {
          _forget(part.hits);
        }
      } else {
        _moments.addAll(rest);
      }
    }
    _readKnockOuts();
    return _moments;
  }

  /// Whether an effect plays a card, and the player sees that plainly.
  bool get _playsPlainly {
    if (_isShown(.play)) return false;
    final used = usedBetween(before, after);
    return _plays.any((move) => !used.contains(move.card!.instanceId));
  }

  bool _hasNewNumbers(MomentHit hit) {
    final MomentHit(card: was, after: now, :power, :powerAfter) = hit;
    return now != null &&
        (power != powerAfter ||
            before.effectiveCost(was, catalog) !=
                after.effectiveCost(now, catalog) ||
            !setEquals(
              before.grantedKeywords(was, catalog),
              after.grantedKeywords(now, catalog),
            ));
  }

  /// [effect] with what it does before it plays a card, and then with the rest,
  /// if there is some.
  List<TableMoment> _inParts(TableMoment effect) {
    final TableMoment(:moment, :seat, :card, :hits, :by, :isInNewTurn) = effect;
    final givesLater = !givesFirst(before, after, catalog);
    final allLater = !_comesFirst(
      before,
      after,
      catalog,
      (step) =>
          step is TargetedEffect ||
          step is KoAllEffect ||
          _changesNumbers(step),
    );
    final source = by ?? card;
    final later = [
      for (final hit in hits)
        // Its own knockout is what began it, and not what it does.
        if (!(hit.isKnockedOut && hit.card.instanceId == source?.instanceId) &&
            (allLater || givesLater && _hasNewNumbers(hit)))
          hit,
    ];
    if (later.isEmpty) return [effect];
    final moves = {
      for (final move in effect.shows.whereType<CardMoved>())
        if (later.any((hit) => hit.card.instanceId == move.card?.instanceId))
          move,
    };
    return [
      TableMoment(
        moment: moment,
        seat: seat,
        // Its name is said on it also if something happens to it later.
        card:
            card ??
            (later.any((hit) => hit.card.instanceId == source?.instanceId)
                ? _cardOf(after, source!.instanceId)
                : null),
        by: by,
        from: effect.from,
        to: effect.to,
        hits: [
          for (final hit in hits)
            if (!later.contains(hit)) hit,
        ],
        word: effect.word,
        shows: effect.shows.difference(moves),
        isInNewTurn: isInNewTurn,
      ),
      TableMoment(
        moment: .effect,
        seat: seat,
        by: source,
        from: source != null && _cardOf(after, source.instanceId) != null
            ? .card(source.instanceId)
            : .trash(seat),
        hits: later,
        shows: moves,
        isInNewTurn: isInNewTurn,
      ),
    ];
  }

  /// Whether the last effect did [moment].
  bool _isOfEffect(TableMoment moment) {
    final id = (moment.card ?? moment.hits.first.card).instanceId;
    final effect = _news.lastIndexWhere(_isUse);
    return effect >= 0 &&
        _news
            .skip(effect)
            .any(
              (entry) => switch (entry.type) {
                'cardPlayed' => entry.sourceInstanceId == id,
                'energyAttached' => entry.targetInstanceIds.contains(id),
                _ => false,
              },
            );
  }

  /// Whether something came of an effect that is not about a card in play.
  bool get _hasOutcome =>
      before.turnNumber == after.turnNumber &&
      effects.any(
        (effect) =>
            effect is CardsRevealed ||
            effect is EnergyMoved ||
            effect is CardMoved && effect.isDrawn,
      );

  int _power(ProjectedGameState state, PlayerSeat seat, CardInstance card) =>
      state.effectivePower(seat, card, catalog);

  MomentHit _hit(
    PlayerSeat seat,
    CardInstance card, {
    CardMoved? move,
    String? label,
    bool isGood = false,
  }) {
    _told.add(card.instanceId);
    final now = _cardOf(after, card.instanceId);
    return MomentHit(
      seat: seat,
      card: card,
      power: _power(before, seat, card),
      after: now,
      powerAfter: now == null ? null : _power(after, seat, now),
      goesTo: move?.to,
      isKnockedOut: _knockedOut.contains(card.instanceId),
      label: label,
      isGood: isGood,
    );
  }

  static CardInstance? _cardOf(ProjectedGameState state, String id) =>
      state.findInPlay(id)?.$2;

  static String _signed(int value) => value < 0 ? '−${-value}' : '+$value';

  CardMoved? _leaving(String id) {
    for (final move in _moves) {
      if (move.from == TablePlace.card(id) &&
          _cardOf(before, id) != null &&
          _cardOf(after, id) == null) {
        return move;
      }
    }
    return null;
  }

  void _readAttack() {
    final battle = before.battle;
    final ended = effects.whereType<AttackEnded>().firstOrNull;
    if (battle == null || ended == null || !ended.landed) return;
    final target = _cardOf(before, battle.targetInstanceId);
    if (target == null) return;
    final id = target.instanceId;
    final by = _cardOf(before, battle.attackerInstanceId);
    if (id == before.boardOf(ended.seat).leader.instanceId) {
      if (!_isShown(.life)) return;
      _moments.add(
        TableMoment(
          moment: .life,
          seat: battle.attackerSeat,
          hits: [_hit(ended.seat, target)],
          by: by,
          from: .card(battle.attackerInstanceId),
          shows: {ended},
        ),
      );
    } else if (_leaving(id) case final move? when _isShown(.knockOut)) {
      _moments.add(
        TableMoment(
          moment: .knockOut,
          seat: battle.attackerSeat,
          hits: [_hit(ended.seat, target, move: move)],
          by: by,
          from: .card(battle.attackerInstanceId),
          shows: {ended, move},
        ),
      );
    }
    // Its blow and its flight are there without this, too.
    _told.add(id);
  }

  void _readBlock() {
    final target = before.battle?.targetInstanceId;
    if (target == null) return;
    for (final entry in _news) {
      final id = entry.sourceInstanceId;
      if (entry.type != 'blockerDeclared' || id == null) continue;
      _told.add(id);
      final card = _cardOf(after, id);
      final seat = entry.actor;
      if (card == null || seat == null || !_isShown(.block)) continue;
      _moments.add(
        TableMoment(
          moment: .block,
          seat: seat,
          card: card,
          from: .card(target),
        ),
      );
    }
  }

  void _readCounter() {
    final battle = before.battle;
    if (battle == null) return;
    final target = _cardOf(before, battle.targetInstanceId);
    for (final entry in _news) {
      if (entry.type != 'counterPlayed' && entry.type != 'counterEventPlayed') {
        continue;
      }
      final move = _moves
          .where((move) => move.card?.instanceId == entry.sourceInstanceId)
          .firstOrNull;
      final card = move?.card;
      if (target == null || move == null || card == null) continue;
      _told.add(card.instanceId);
      final now = _cardOf(after, target.instanceId);
      if (now == null || after.battle == null || !_isShown(.counter)) continue;
      final gain =
          _power(after, battle.defenderSeat, now) -
          _power(before, battle.defenderSeat, target);
      _moments.add(
        TableMoment(
          moment: .counter,
          seat: battle.defenderSeat,
          card: card,
          from: move.from,
          to: move.to,
          hits: [
            _hit(
              battle.defenderSeat,
              target,
              label: gain > 0 ? _signed(gain) : null,
              isGood: true,
            ),
          ],
          shows: {move},
        ),
      );
    }
  }

  void _readEnergy() {
    for (final attached in effects.whereType<EnergyAttached>()) {
      for (final card in before.cardsInPlay(attached.seat)) {
        final now = _cardOf(after, card.instanceId);
        if (attached.to != TablePlace.card(card.instanceId) || now == null) {
          continue;
        }
        if (!_isShown(.energy)) continue;
        final amount = now.attachedEnergy - card.attachedEnergy;
        final hit = _hit(attached.seat, card);
        final gain = hit.powerAfter! - hit.power;
        _moments.add(
          TableMoment(
            moment: .energy,
            seat: attached.seat,
            by: card,
            hits: [hit],
            from: .energy(attached.seat),
            energy: amount,
            word: gain > 0
                ? '${_signed(gain)}!'
                : '+$amount ${catalog.words.energy}!',
            shows: {attached},
          ),
        );
      }
    }
  }

  /// The cards that come into play.
  Iterable<CardMoved> get _plays => _moves.where(
    (move) => switch (move.card?.instanceId) {
      final id? =>
        move.to == TablePlace.card(id) &&
            _cardOf(after, id) != null &&
            (_cardOf(before, id) == null ||
                before.boardOf(move.seat).unplaced.contains(id)),
      null => false,
    },
  );

  void _readPlays() {
    if (!_isShown(.play)) return;
    for (final move in _plays) {
      _moments.add(
        TableMoment(
          moment: .play,
          seat: move.seat,
          card: move.card,
          from: move.from,
          to: move.to,
          shows: {move},
        ),
      );
    }
  }

  /// The cards in play that an effect has changed.
  List<(MomentHit, CardMoved?)> _changes() {
    final hits = <(MomentHit, CardMoved?)>[];
    // These end by themselves with a battle or a turn.
    final isSameTurn =
        before.turnNumber == after.turnNumber &&
        before.activePlayer == after.activePlayer;
    final isSameBattle = before.battle == null || after.battle != null;
    // They paid with it, or made room.
    final ownDoing = {
      for (final entry in _news) ...[
        if (entry.type == 'attackDeclared' || entry.type == 'abilityActivated')
          ?entry.sourceInstanceId,
        if (entry.type == 'cardPlayed') ...entry.targetInstanceIds,
      ],
    };
    for (final seat in PlayerSeat.values) {
      for (final card in before.cardsInPlay(seat)) {
        final id = card.instanceId;
        // Nobody has seen how it was.
        if (_told.contains(id) || before.boardOf(seat).unplaced.contains(id)) {
          continue;
        }
        final now = _cardOf(after, id);
        if (now == null) {
          final move = _leaving(id);
          if (move == null || ownDoing.contains(id)) continue;
          hits.add((_hit(seat, card, move: move), move));
          continue;
        }
        if (!isSameTurn) continue;
        final label = _change(
          seat,
          card,
          now,
          isSameBattle: isSameBattle,
          rests: !ownDoing.contains(id),
        );
        if (label case (final text, final isGood)) {
          hits.add((_hit(seat, card, label: text, isGood: isGood), null));
        }
      }
    }
    return hits;
  }

  /// What is new about a card, and whether that is good for its player.
  (String, bool)? _change(
    PlayerSeat seat,
    CardInstance card,
    CardInstance now, {
    required bool isSameBattle,
    required bool rests,
  }) {
    if (isSameBattle && card.attachedEnergy == now.attachedEnergy) {
      final gain = _power(after, seat, now) - _power(before, seat, card);
      if (gain != 0) return (_signed(gain), gain > 0);
    }
    final cost =
        after.effectiveCost(now, catalog) - before.effectiveCost(card, catalog);
    if (cost != 0) return ('${_signed(cost)} cost', cost > 0);
    if (rests && card.rested != now.rested) {
      return now.rested ? ('Rested', false) : ('Active', true);
    }
    final gained = after
        .grantedKeywords(now, catalog)
        .difference(before.grantedKeywords(card, catalog));
    if (gained.isEmpty) return null;
    return switch (gained.first) {
      .silenced => ('No effect', false),
      .cannotAttack => ('Can’t attack', false),
      .cannotBlock => ('Can’t block', false),
      .cannotBeRested || .staysRested => null,
      _ => ('Stronger', true),
    };
  }

  void _readEffects() {
    final event = _news
        .where(
          (entry) =>
              entry.type == 'cardPlayed' &&
              _typeOf(entry.sourceInstanceId) == .event,
        )
        .firstOrNull;
    final uses = [
      for (final entry in _news)
        if (_uses.contains(entry.type) &&
            entry.sourceInstanceId != null &&
            entry.sourceInstanceId != event?.sourceInstanceId)
          entry,
    ];
    final asked = before.pendingPrompt;
    final isAnswer = switch (asked) {
      null => false,
      VisiblePrompt(:final prompt) =>
        prompt is SelectTargetsPrompt || prompt is SelectFromRevealedPrompt,
      WaitingOnOpponentPrompt() => true,
    };
    // Whose effect the answer is about was said when it began.
    if (uses.isEmpty && event == null && isAnswer) {
      if (before.log.where(_canAsk).lastOrNull case final entry?) {
        uses.add(entry);
      }
    }
    if (uses.isEmpty && event == null) return;
    final styled = event != null ? _isShown(.event) : _isShown(.effect);
    if (!styled) return;
    final changes = _changes();
    // The rest comes with the answer.
    if (event == null &&
        changes.isEmpty &&
        after.pendingPrompt != null &&
        !_hasOutcome) {
      return;
    }
    if (event == null &&
        changes.isEmpty &&
        isAnswer &&
        !_news.any(_isUse) &&
        !_hasOutcome) {
      return;
    }
    final hits = [for (final (hit, _) in changes) hit];
    final moves = {for (final (_, move) in changes) ?move};
    if (event != null) {
      final move = _moves
          .where((move) => move.card?.instanceId == event.sourceInstanceId)
          .firstOrNull;
      if (move == null) return _forget(hits);
      _moments.add(
        TableMoment(
          moment: .event,
          seat: move.seat,
          card: move.card,
          from: move.from,
          to: move.to,
          hits: hits,
          word: '${catalog.words.event.toUpperCase()}!',
          shows: {move, ...moves},
        ),
      );
      return;
    }
    // One card says it for all that happens at once.
    final use = uses.last;
    final id = use.sourceInstanceId!;
    final seat = use.actor;
    if (seat == null) return _forget(hits);
    final card = _cardOf(after, id);
    final isHit = hits.any((hit) => hit.card.instanceId == id);
    _moments.add(
      TableMoment(
        moment: .effect,
        seat: seat,
        // Not once more, if it is one of those that change.
        card: isHit ? null : card,
        by: _find(id),
        from: card == null && !isHit ? .trash(seat) : .card(id),
        hits: hits,
        word: _wordFor(use),
        shows: moves,
        isInNewTurn: _news
            .takeWhile((entry) => entry != use)
            .any((entry) => entry.type == 'turnStarted'),
      ),
    );
  }

  void _forget(List<MomentHit> hits) =>
      _told.removeAll(hits.map((hit) => hit.card.instanceId));

  static bool _isUse(GameLogEntry entry) => _uses.contains(entry.type);

  static bool _canAsk(GameLogEntry entry) =>
      entry.sourceInstanceId != null &&
      (_isUse(entry) ||
          entry.type == 'cardPlayed' ||
          entry.type == 'counterEventPlayed');

  CardInstance? _find(String? id) {
    if (id == null) return null;
    if (_cardOf(after, id) case final card?) return card;
    for (final seat in PlayerSeat.values) {
      for (final card in after.boardOf(seat).trash) {
        if (card.instanceId == id) return card;
      }
    }
    // It went back to a hand or a deck.
    return _cardOf(before, id);
  }

  /// What was used last before the first knockout, or what asked for it.
  GameLogEntry? get _knockOutCause {
    final uses = _news
        .takeWhile((entry) => entry.type != 'characterKo')
        .where(_canAsk);
    return uses.lastOrNull ??
        (before.pendingPrompt == null
            ? null
            : before.log.where(_canAsk).lastOrNull);
  }

  CardType? _typeOf(String? id) => catalog[_find(id)?.cardId ?? '']?.type;

  String _wordFor(GameLogEntry use) {
    final card = catalog[_find(use.sourceInstanceId)?.cardId ?? ''];
    final trigger = card?.abilities
        .where((ability) => ability.id == use.abilityId)
        .firstOrNull
        ?.trigger;
    final words = switch (trigger) {
      .onPlay => card?.type == .event ? 'Main' : 'On Play',
      .whenAttacking => 'Attack',
      .onBlock => 'On Block',
      .onKO => 'On ${catalog.words.knockedOut}',
      .activateMain => 'Main',
      _ => 'Effect',
    };
    return '${words.toUpperCase()}!';
  }

  void _readKnockOuts() {
    if (!_isShown(.knockOut)) return;
    final hits = <MomentHit>[];
    final shows = <TableEffect>{};
    for (final seat in PlayerSeat.values) {
      for (final card in before.cardsInPlay(seat)) {
        final id = card.instanceId;
        if (_told.contains(id) || !_knockedOut.contains(id)) continue;
        final move = _leaving(id);
        if (move == null) continue;
        hits.add(_hit(seat, card, move: move));
        shows.add(move);
      }
    }
    if (hits.isEmpty) return;
    final cause = _knockOutCause;
    _moments.add(
      TableMoment(
        moment: .knockOut,
        seat: cause?.actor ?? hits.first.seat.opponent,
        by: _find(cause?.sourceInstanceId),
        hits: hits,
        shows: shows,
      ),
    );
  }
}
