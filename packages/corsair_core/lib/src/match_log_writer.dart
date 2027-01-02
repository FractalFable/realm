import 'ability.dart';
import 'card_catalog.dart';
import 'counted.dart';
import 'game_state.dart';
import 'match_rules.dart';

/// Where a card is, for the log. [shown] is in between: a player looks at it,
/// or an effect has taken it out of one place and not put it into another yet.
enum _Place { play, hand, deck, life, trash, shown }

typedef _Spot = ({_Place place, PlayerSeat owner, CardInstance card});

/// Writes what happens in a match into [GameState.log].
///
/// The engine names what players do. Everything else that changes is found by
/// comparing the match with [GameState.mark], so an effect cannot be forgotten.
class const MatchLogWriter(final CardCatalog catalog) {
  /// [state] from which on changes are written down.
  GameState begin(GameState state) =>
      state.copyWith(mark: LogMark.of(state, []));

  /// [state] once nothing is written down any more.
  GameState end(GameState state) => state.copyWith(clearMark: true);

  /// [state] with an entry for everything that has changed since its mark.
  ///
  /// [explained] are cards of which the last entry says where they went or that
  /// they were rested, and [explainsEnergy] whether it is about the Energy, too.
  GameState catchUp(
    GameState state, {
    PlayerSeat? actor,
    String? sourceInstanceId,
    String? abilityId,
    Set<String> explained = const {},
    bool explainsEnergy = false,
  }) {
    final mark = state.mark;
    if (mark == null || mark.isOf(state) && mark.notes.isEmpty) {
      return state;
    }
    final lines = <_Line>[
      for (final seat in PlayerSeat.values)
        if (!identical(mark.boardOf(seat), state.boardOf(seat)) ||
            !identical(mark.prompt, state.pendingPrompt)) ...[
          ..._moves(mark, state, seat, explained),
          if (!explainsEnergy)
            ..._energy(mark.boardOf(seat), state.boardOf(seat)),
          ..._rested(mark.boardOf(seat), state.boardOf(seat), explained),
          ..._turnedLife(mark.boardOf(seat), state.boardOf(seat)),
        ],
      ..._modifiers(mark, state),
      ..._restrictions(mark, state),
      for (final note in mark.notes)
        _Line('abilitySkipped', 'ability', hidden: note),
    ];
    mark.notes.clear();
    final source = _isPublic(state, sourceInstanceId) ? sourceInstanceId : null;
    return state.copyWith(
      mark: LogMark.of(state, mark.notes),
      log: lines.isEmpty
          ? null
          : [
              ...state.log,
              for (final line in lines)
                GameLogEntry(
                  sequence: state.sequence,
                  turnNumber: state.turnNumber,
                  actor: line.actor ?? actor,
                  type: line.type,
                  kind: line.kind,
                  message: line.message,
                  hidden: line.hidden,
                  hiddenFor: line.hiddenFor,
                  sourceInstanceId: source,
                  abilityId: source == null ? null : abilityId,
                  targetInstanceIds: line.targets,
                  revealedCardIds: line.revealed,
                ),
            ],
    );
  }

  // Cards ---------------------------------------------------------------------

  Iterable<_Line> _moves(
    LogMark mark,
    GameState state,
    PlayerSeat seat,
    Set<String> explained,
  ) sync* {
    final before = _spots(mark.boardOf(seat), state.boardOf(seat), mark.prompt);
    final after = _spots(
      state.boardOf(seat),
      mark.boardOf(seat),
      state.pendingPrompt,
    );
    final shuffled = mark.rngState != state.rngState;
    // Several cards can go to one end together, not only the outermost one.
    final deck = state.boardOf(seat).deck;
    bool isNew(CardInstance card) =>
        after.containsKey(card.instanceId) &&
        before[card.instanceId]?.place != .deck;
    final onTop = {for (final card in deck.takeWhile(isNew)) card.instanceId};
    final atBottom = {
      for (final card in deck.reversed.takeWhile(isNew)) card.instanceId,
    };
    final groups = <(_Place, _Place, bool, String, bool), List<CardInstance>>{};
    for (final id in {...before.keys, ...after.keys}) {
      final old = before[id];
      final now = after[id];
      final from = old?.place ?? .shown;
      final to = now?.place ?? .shown;
      if (from == to || explained.contains(id)) {
        continue;
      }
      // The prompt says that a player looks at them.
      if (to == .shown && now == null) {
        continue;
      }
      final isPublic =
          from == .play ||
          to == .play ||
          from == .trash ||
          to == .trash ||
          from == .life && old!.card.faceUp ||
          to == .life && now!.card.faceUp;
      // After a shuffle nobody may learn where the card is. And in a deck of
      // only new cards, nothing shows to which end they went.
      final end = to != .deck || shuffled || onTop.length == deck.length
          ? ''
          : onTop.contains(id)
          ? 'the top of '
          : atBottom.contains(id)
          ? 'the bottom of '
          : '';
      final atRandom = from == .hand && mark.byChance.contains(id);
      (groups[(from, to, isPublic, end, atRandom)] ??= []).add(
        (now ?? old!).card,
      );
    }
    for (final MapEntry(key: (from, to, isPublic, end, atRandom), value: cards)
        in groups.entries) {
      final names = _names(cards);
      final count = counted(cards.length, 'card');
      String text(String what) => switch ((from, to)) {
        (.deck, .hand) => '${_of(seat)} drew $what.',
        (.shown, .play) => '$what went to the board.',
        (_, .shown) => '${_of(seat)} looked at $what.',
        (_, .play) => '$what went from ${_zone(seat, from)} to the board.',
        (.shown, _) => '$what went to $end${_zone(seat, to)}.',
        // Or it reads as if the owner of the hand had chosen them.
        _ =>
          '${atRandom ? 'At random, ' : ''}$what went from '
              '${_zone(seat, from)} to $end${_zone(seat, to)}.',
      };
      final ownerSees =
          from == .hand || to == .hand || from == .shown || to == .shown;
      yield _Line(
        atRandom
            ? 'cardsWentAtRandom'
            : from == .deck && to == .hand
            ? 'cardsDrawn'
            : 'cardsWent',
        switch ((from, to)) {
          (.deck, .hand) => 'draw',
          (.life, _) || (_, .life) => 'life',
          (_, .shown) || (.shown, _) => 'search',
          _ => 'move',
        },
        actor: seat,
        message: text(isPublic ? names : count),
        hidden: isPublic ? null : text(names),
        hiddenFor: !isPublic && ownerSees ? seat : null,
        targets: [
          if (isPublic)
            for (final c in cards) c.instanceId,
        ],
        // Those left of a search were in the deck as well. A Life card that
        // asked about its trigger was not.
        revealed: [
          if (to == .trash &&
              (from == .deck ||
                  atRandom ||
                  from == .shown && mark.prompt is SelectFromRevealedPrompt))
            for (final c in cards) c.cardId,
        ],
      );
    }
  }

  String _zone(PlayerSeat seat, _Place place) =>
      "${_of(seat)}'s ${switch (place) {
        .play => 'board',
        .hand => 'hand',
        .deck => 'deck',
        .life => catalog.words.life,
        .trash => catalog.words.trash,
        .shown => 'cards',
      }}";

  /// The cards of [board] that are not where [other] has them, or that can be
  /// somewhere else in it.
  Map<String, _Spot> _spots(
    PlayerBoardState board,
    PlayerBoardState other,
    PendingPrompt? prompt,
  ) {
    final seat = board.seat;
    final trash = {for (final card in board.trash) card.instanceId};
    return {
      for (final (place, cards, others)
          in <(_Place, Iterable<CardInstance>, Object)>[
            (_Place.play, board.characters, other.characters),
            (_Place.play, [?board.stage], const <CardInstance>[]),
            (_Place.hand, board.hand, other.hand),
            (_Place.deck, board.deck, other.deck),
            (_Place.life, board.life, other.life),
            (_Place.trash, board.trash, other.trash),
            (
              _Place.shown,
              switch (prompt) {
                SelectFromRevealedPrompt(:final player, :final revealedCards)
                    when player == seat =>
                  // Those of the trash are still there, where everybody sees them.
                  revealedCards.where(
                    (card) => !trash.contains(card.instanceId),
                  ),
                LifeTriggerPrompt(:final player, :final lifeCard)
                    when player == seat =>
                  [lifeCard],
                _ => const <CardInstance>[],
              },
              const <CardInstance>[],
            ),
          ])
        if (!identical(cards, others))
          for (final card in cards)
            card.instanceId: (place: place, owner: seat, card: card),
    };
  }

  Iterable<_Line> _rested(
    PlayerBoardState before,
    PlayerBoardState after,
    Set<String> explained,
  ) sync* {
    final old = {for (final c in _inPlay(before)) c.instanceId: c};
    for (final rested in [true, false]) {
      final cards = [
        for (final card in _inPlay(after))
          if (old[card.instanceId] case final was?
              when was.rested != card.rested &&
                  card.rested == rested &&
                  !explained.contains(card.instanceId))
            card,
      ];
      if (cards.isNotEmpty) {
        yield _Line(
          rested ? 'cardsRested' : 'cardsReadied',
          'state',
          actor: after.seat,
          message:
              "${_of(after.seat)}'s ${_names(cards)} became "
              '${rested ? 'rested' : 'active'}.',
          targets: [for (final c in cards) c.instanceId],
        );
      }
    }
  }

  Iterable<_Line> _turnedLife(
    PlayerBoardState before,
    PlayerBoardState after,
  ) sync* {
    if (identical(before.life, after.life)) {
      return;
    }
    final old = {for (final c in before.life) c.instanceId: c};
    for (final faceUp in [true, false]) {
      final cards = [
        for (final card in after.life)
          if (old[card.instanceId] case final was?
              when was.faceUp != card.faceUp && card.faceUp == faceUp)
            card,
      ];
      if (cards.isNotEmpty) {
        yield _Line(
          'lifeTurned',
          'life',
          actor: after.seat,
          message:
              "${_names(cards)} in ${_of(after.seat)}'s ${catalog.words.life} "
              'was turned face ${faceUp ? 'up' : 'down'}.',
        );
      }
    }
  }

  // Energy --------------------------------------------------------------------

  Iterable<_Line> _energy(
    PlayerBoardState before,
    PlayerBoardState after,
  ) sync* {
    final old = {for (final c in _inPlay(before)) c.instanceId: c};
    final now = {for (final c in _inPlay(after)) c.instanceId: c};
    // Energy on a card that has left play is rested now.
    final freed = [
      for (final card in old.values)
        if (!now.containsKey(card.instanceId)) card.attachedEnergy,
    ].fold(0, (sum, count) => sum + count);
    final active = after.activeEnergy - before.activeEnergy;
    final rested = after.restedEnergy - before.restedEnergy - freed;
    final deck = after.energyDeck - before.energyDeck;
    final attached = [
      for (final card in now.values)
        if (card.attachedEnergy - (old[card.instanceId]?.attachedEnergy ?? 0)
            case final more when more != 0)
          (card, more),
    ];
    final word = catalog.words.energy;
    final who = _of(after.seat);
    _Line line(
      String type,
      String message, [
      List<String> targets = const [],
    ]) => _Line(
      type,
      'energy',
      actor: after.seat,
      message: message,
      targets: targets,
    );
    if (attached.isEmpty) {
      switch ((active, rested, deck)) {
        case (0, 0, 0):
          break;
        case (final a, 0, final d) when d < 0 && a == -d:
          yield line('energyGained', '$who gained $a $word.');
        case (0, final r, final d) when d < 0 && r == -d:
          yield line('energyGained', '$who gained $r rested $word.');
        case (_, _, final d) when d > 0:
          yield line('energyReturned', '$who returned $d $word.');
        case (final a, _, 0) when a < 0:
          yield line('energyRested', '$who rested ${-a} $word.');
        case (final a, _, 0) when a > 0:
          yield line('energyReadied', '$who set $a $word active.');
        case _:
          yield line('energyChanged', _energyNow(after));
      }
      return;
    }
    if (deck == 0 && active > 0 && attached.every((pair) => pair.$2 < 0)) {
      yield line('energyReadied', '$who set $active $word active.');
      return;
    }
    for (final (card, more) in attached) {
      final name = _name(card);
      yield line(
        more > 0 ? 'energyAttached' : 'energyTaken',
        more > 0
            ? "$more $word went to $who's $name."
            : "${-more} $word left $who's $name.",
        [card.instanceId],
      );
    }
    if (deck > 0) {
      yield line('energyReturned', '$who returned $deck $word.');
    } else if (deck < 0) {
      yield line('energyChanged', _energyNow(after));
    }
  }

  String _energyNow(PlayerBoardState board) =>
      "${_of(board.seat)}'s ${catalog.words.energy} is now "
      '${board.activeEnergy} active, ${board.restedEnergy} rested, and '
      '${board.energyDeck} in its deck.';

  // Modifiers -----------------------------------------------------------------

  Iterable<_Line> _modifiers(LogMark mark, GameState state) sync* {
    _Line? about(String id, PlayerSeat by, String Function(String name) text) {
      final spot = _find(state, id);
      if (spot == null) {
        return null;
      }
      final isPublic = _isPublic(state, id);
      final name = _name(spot.card);
      return _Line(
        'cardChanged',
        'state',
        actor: by,
        message: text(isPublic ? name : 'A card'),
        hidden: isPublic ? null : text(name),
        hiddenFor: isPublic ? null : spot.owner,
        targets: [if (isPublic) id],
      );
    }

    for (final m in _added(
      mark.powerModifiers,
      state.powerModifiers,
      (m) => (m.targetInstanceId, m.delta, m.isBase, m.sourceSeat),
    )) {
      final line = about(m.targetInstanceId, m.sourceSeat, (name) {
        final spot = _find(state, m.targetInstanceId)!;
        final now = spot.place == .play
            ? ' (now ${state.effectivePower(spot.owner, spot.card, catalog)})'
            : '';
        return m.isBase
            ? '$name got a base power of ${m.delta}'
                  '${_until(m.duration)}$now.'
            : '$name got ${_signed(m.delta)} power${_until(m.duration)}$now.';
      });
      if (line != null) yield line;
    }
    for (final m in _added(
      mark.costModifiers,
      state.costModifiers,
      (m) => (m.targetInstanceId, m.delta, m.isBase, m.sourceSeat),
    )) {
      final line = about(
        m.targetInstanceId,
        m.sourceSeat,
        (name) => '$name got ${_signed(m.delta)} cost${_until(m.duration)}.',
      );
      if (line != null) yield line;
    }
    for (final m in _added(
      mark.keywordModifiers,
      state.keywordModifiers,
      (m) => (m.targetInstanceId, m.keyword, m.sourceSeat),
    )) {
      final line = about(
        m.targetInstanceId,
        m.sourceSeat,
        (name) => switch (m) {
          KeywordModifier(keyword: .cheaperNextPlay, :final count?) =>
            'The next play that fits costs $count '
                '${catalog.words.energy} less because of $name'
                '${_until(m.duration)}.',
          KeywordModifier(keyword: .energyStaysRested, :final count?) =>
            '$count rested ${catalog.words.energy} beside $name will not '
                'become active in the next refresh.',
          KeywordModifier(keyword: .paysToAttack, :final count?) =>
            '$name can only attack if its player trashes $count cards'
                '${_until(m.duration)}.',
          _ =>
            '$name got [${catalog.words.keyword(m.keyword)}]'
                '${m.against == null ? '' : ' against some cards'}'
                '${_until(m.duration)}.',
        },
      );
      if (line != null) yield line;
    }
  }

  Iterable<_Line> _restrictions(LogMark mark, GameState state) sync* {
    for (final r in _added(
      mark.restrictions,
      state.restrictions,
      (r) => (r.what, r.filter, r.sourceSeat),
    )) {
      final whose = switch (r.filter?.owner) {
        null || .self => _of(r.sourceSeat),
        .opponent => _of(r.sourceSeat.opponent),
        .any => null,
      };
      final cards = whose == null ? 'Some cards' : "Some of $whose's cards";
      yield _Line(
        'restricted',
        'state',
        actor: r.sourceSeat,
        message: switch (r.what) {
          .play =>
            '$cards cannot be played${r.fromHand ? ' from hand' : ''}'
                '${_until(r.duration)}.',
          .block => '$cards cannot block${_until(r.duration)}.',
          .draw =>
            "Effects of $whose's cards cannot draw${_until(r.duration)}.",
          .lifeToHand =>
            "Effects of $whose's cards cannot take "
                '${catalog.words.life} into hand${_until(r.duration)}.',
          .setEnergyActive =>
            "Effects of $whose's cards cannot set "
                '${catalog.words.energy} active${_until(r.duration)}.',
        },
      );
    }
  }

  /// What [after] has more than [before]. [keyOf] leaves out how long it lasts,
  /// which can change without anything new.
  static Iterable<T> _added<T>(
    List<T> before,
    List<T> after,
    Object Function(T item) keyOf,
  ) sync* {
    if (identical(before, after)) {
      return;
    }
    final left = <Object, int>{};
    for (final item in before) {
      left.update(keyOf(item), (count) => count + 1, ifAbsent: () => 1);
    }
    for (final item in after) {
      final count = left[keyOf(item)] ?? 0;
      if (count > 0) {
        left[keyOf(item)] = count - 1;
      } else {
        yield item;
      }
    }
  }

  static String _signed(int value) => value < 0 ? '$value' : '+$value';

  static String _until(ModifierDuration duration) => switch (duration) {
    .thisBattle => ' during this battle',
    .thisTurn => ' this turn',
    .untilStartOfNextTurn => ' until the next turn of its player starts',
    .untilEndOfOpponentTurn => " until the opponent's turn ends",
    .untilEndOfNextTurn => ' until the next turn of its player ends',
    .continuous => '',
  };

  // Words ---------------------------------------------------------------------

  static String _of(PlayerSeat seat) => seat.name.toUpperCase();

  String _name(CardInstance card) => catalog.of(card).nameWithId;

  /// The names of [cards] in a sentence.
  String _names(List<CardInstance> cards) =>
      joinInWords([for (final card in cards) _name(card)]);

  static List<CardInstance> _inPlay(PlayerBoardState board) => [
    board.leader,
    ...board.characters,
    ?board.stage,
  ];

  _Spot? _find(GameState state, String id) {
    for (final board in [state.p1, state.p2]) {
      for (final (place, cards) in [
        (_Place.play, _inPlay(board)),
        (_Place.hand, board.hand),
        (_Place.trash, board.trash),
        (_Place.life, board.life),
        (_Place.deck, board.deck),
      ]) {
        for (final card in cards) {
          if (card.instanceId == id) {
            return (place: place, owner: board.seat, card: card);
          }
        }
      }
    }
    return null;
  }

  /// Whether both players see the card [id] where it is.
  bool _isPublic(GameState state, String? id) =>
      switch (id == null ? null : _find(state, id)) {
        (place: .play || .trash, owner: _, card: _) => true,
        (place: .life, owner: _, :final card) => card.faceUp,
        _ => false,
      };
}

/// [parts] as they are listed in a sentence.
String joinInWords(List<String> parts) => switch (parts) {
  [] => '',
  [final only] => only,
  [final one, final two] => '$one and $two',
  _ => '${parts.take(parts.length - 1).join(', ')}, and ${parts.last}',
};

class const _Line(
  final String type,
  final String kind, {
  final PlayerSeat? actor,
  final String message = '',
  final String? hidden,
  final PlayerSeat? hiddenFor,
  final List<String> targets = const [],
  final List<String> revealed = const [],
});
