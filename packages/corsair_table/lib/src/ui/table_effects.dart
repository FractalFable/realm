import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/revealed_cards.dart';
import '../cubit/table_state.dart';
import '../look/card_power.dart';
import '../look/player_look.dart';
import '../look/player_looks.dart';
import '../look/power.dart';
import 'ability_labels.dart';
import 'attack_arrow.dart';
import 'band_mesh.dart';
import 'banner_letters.dart';
import 'card_picker.dart';
import 'card_tile.dart';
import 'edge_shapes.dart';
import 'energy_card.dart';
import 'energy_moves.dart';
import 'life_moves.dart';
import 'moment_events.dart';
import 'moment_pen.dart';
import 'moment_scene.dart';
import 'moment_show.dart';
import 'table_shake.dart';
import 'table_zones.dart';

part 'card_reveal.dart';
part 'table_drag.dart';
part 'table_moments.dart';
part 'trigger_reveal.dart';

/// A place on the table from which, or to which, something can move.
extension type const TablePlace._(String id) {
  /// Where a card is, in play or in a hand that can be seen.
  new card(String instanceId) : id = 'card:$instanceId';

  new life(PlayerSeat seat) : id = 'life:${seat.name}';
  new deck(PlayerSeat seat) : id = 'deck:${seat.name}';
  new trash(PlayerSeat seat) : id = 'trash:${seat.name}';

  /// A hand whose cards cannot be seen.
  new hand(PlayerSeat seat) : id = 'hand:${seat.name}';
  new energy(PlayerSeat seat) : id = 'energy:${seat.name}';

  /// A place for a Character on the side at the bottom, from the left.
  new spot(int index) : id = 'spot:$index';

  /// The picture of [new energy], where there is one.
  new energyArt(PlayerSeat seat) : id = 'energyArt:${seat.name}';

  /// The middle between the boards, as large as a card. From there comes a
  /// Character for which its player has just chosen a place.
  const new middle() : id = 'middle';

  /// Both boards together, as much of them as can be seen.
  const new boards() : id = 'boards';

  bool get isCard => id.startsWith('card:');
}

/// Something that happened on the table, and that is worth showing.
@immutable
sealed class const TableEffect();

/// How a card moves.
enum CardMoveStyle {
  /// Straight to its new place.
  plain,

  /// Large in the middle for a moment, because it would be gone unread.
  shown,

  /// Shaken, and then thrown off the board.
  knockedOut,
}

/// A card went from one place to another.
final class const CardMoved({
  /// Whose card it is.
  required final PlayerSeat seat,
  required final TablePlace from,
  required final TablePlace to,

  /// The card, or `null` if only its back can be seen.
  required final CardInstance? card,
  final CardMoveStyle style = .plain,

  /// Whether it was face down before.
  final bool turnsUp = false,

  /// Whether it went from a deck to a hand.
  final bool isDrawn = false,
}) extends TableEffect;

/// Energy was attached to a card.
final class const EnergyAttached({
  required final PlayerSeat seat,
  required final TablePlace to,
}) extends TableEffect;

/// A player got Energy from its deck, or returned some to it.
final class const EnergyMoved({
  required final PlayerSeat seat,
  required final EnergyMove move,
}) extends TableEffect;

/// An attack ended at [target]: it [landed], or it was fended off.
final class const AttackEnded({
  /// Who was attacked.
  required final PlayerSeat seat,
  required final TablePlace target,
  required final bool landed,
}) extends TableEffect;

/// A player showed cards that the viewer would not see otherwise.
final class const CardsRevealed(final RevealedCards cards) extends TableEffect;

/// It is now the turn of [seat], which can be [another] one in a row.
final class const TurnPassed(
  final PlayerSeat seat, {
  final bool another = false,
}) extends TableEffect;

/// Whether [after] is the same match as [before], one step or more later.
bool goesOnFrom(TableActive before, TableActive after) {
  final from = before.projectedState;
  final to = after.projectedState;
  return from.matchId == to.matchId &&
      from.viewer == to.viewer &&
      before.mode == after.mode &&
      (after.mode == .replay
          // Not while somebody looks for a place in the replay.
          ? after.replayStep == (before.replayStep ?? 0) + 1
          : to.sequence > from.sequence);
}

/// Whether [table] is a match in which nobody has had a turn. The bot can have
/// chosen who begins before the table is seen, so the hands may be there.
bool isBeforeFirstTurn(TableActive table) =>
    table.mode != .replay &&
    switch (table.projectedState.phase) {
      .chooseTurnOrder || .mulligan => true,
      _ => false,
    };

/// Who put back an opening hand for a new one between [before] and [after].
Set<PlayerSeat> newHandsBetween(
  ProjectedGameState before,
  ProjectedGameState after,
) => {
  for (final entry in after.log.skip(before.log.length))
    // Only the words say it.
    if (entry.type == 'mulligan' && !entry.message.contains('kept the'))
      ?entry.actor,
};

/// How the hands came to a table that opens with them.
List<TableEffect> openingEffects(ProjectedGameState state) => [
  for (final seat in PlayerSeat.values) ..._handOf(state.boardOf(seat)),
];

Iterable<CardMoved> _handOf(ProjectedPlayerBoard board) =>
    switch (board.visibleHand) {
      final hand? => hand.map((card) => _drawn(board.seat, card)),
      null => Iterable.generate(
        board.handCount,
        (_) => _drawn(board.seat, null),
      ),
    };

CardMoved _drawn(PlayerSeat seat, CardInstance? card) => CardMoved(
  seat: seat,
  from: .deck(seat),
  to: card == null ? .hand(seat) : .card(card.instanceId),
  card: card,
  turnsUp: card != null,
  isDrawn: true,
);

/// What happened between [before] and [after], in the order to show it. The
/// viewer has decided nothing in a match that [isWatched].
List<TableEffect> tableEffectsBetween(
  ProjectedGameState before,
  ProjectedGameState after, {
  bool isWatched = false,
}) {
  final reveals = cardsRevealedBetween(before, after, isWatched: isWatched);
  // They go to the trash from the middle, after they have been read.
  final read = {
    for (final cards in reveals) ...[?cards.lifeCardId, ...cards.trashedIds],
  };
  bool isRead(TableEffect effect) =>
      effect is CardMoved &&
      effect.to == TablePlace.trash(effect.seat) &&
      read.contains(effect.card?.instanceId);
  return [
    ?_blowBetween(before, after),
    for (final seat in PlayerSeat.values)
      ?_energyBetween(before.boardOf(seat), after.boardOf(seat)),
    for (final seat in PlayerSeat.values)
      if (newHandsBetween(before, after).contains(seat))
        ..._handOf(after.boardOf(seat))
      else
        ..._movesOf(
          before.boardOf(seat),
          after.boardOf(seat),
          lives: LifeMoves(before: before, after: after, seat: seat),
        ).where((effect) => !isRead(effect)),
    ...reveals.map(CardsRevealed.new),
    if (!after.isGameOver)
      if (before.activePlayer != after.activePlayer)
        TurnPassed(after.activePlayer)
      else if (before.nextTurnOf == after.activePlayer &&
          before.turnNumber < after.turnNumber)
        TurnPassed(after.activePlayer, another: true),
  ];
}

/// The names of the cards that were played between [before] and [after] and
/// whose abilities leave something out, or of the Leaders with that if there was
/// no [before].
Set<String> unfinishedPlayed(
  ProjectedGameState? before,
  ProjectedGameState after,
  CardCatalog catalog,
) {
  final unfinished = catalog.manifest.cards.where((card) => card.isUnfinished);
  if (before == null) {
    final leaders = {
      for (final seat in PlayerSeat.values) after.boardOf(seat).leader.cardId,
    };
    return {
      for (final card in unfinished)
        if (leaders.contains(card.id)) card.nameWithId,
    };
  }
  const played = {
    'cardPlayed', 'counterEventPlayed', 'lifeTriggerActivated', //
  };
  // Each names one card. That is all the opponent may know of one that has gone
  // back to a hand or a deck since.
  final texts = [
    for (final entry in after.log)
      if (entry.sequence > before.sequence && played.contains(entry.type))
        entry.message,
  ];
  return {
    for (final card in unfinished)
      if (texts.any((text) => text.contains(card.nameWithId))) card.nameWithId,
  };
}

AttackEnded? _blowBetween(ProjectedGameState before, ProjectedGameState after) {
  final battle = before.battle;
  if (battle == null) return null;
  final target = battle.targetInstanceId;
  final seat = battle.defenderSeat;
  final landed =
      after.findInPlay(target) == null ||
      after.boardOf(seat).life.length < before.boardOf(seat).life.length ||
      after.winner == seat.opponent;
  // A Life card can ask its owner something before the battle is over. By then
  // the blow has been seen.
  final fendedOff = after.battle == null && before.pendingPrompt == null;
  return landed || fendedOff
      ? AttackEnded(seat: seat, target: .card(target), landed: landed)
      : null;
}

EnergyMoved? _energyBetween(
  ProjectedPlayerBoard before,
  ProjectedPlayerBoard after,
) {
  final gained = before.energyDeck - after.energyDeck;
  if (gained == 0) return null;
  final active = after.activeEnergy - before.activeEnergy;
  final rested = after.restedEnergy - before.restedEnergy;
  return EnergyMoved(
    seat: after.seat,
    move: EnergyMove(
      isGain: gained > 0,
      amount: gained.abs(),
      isRested: gained > 0
          ? rested > 0 && active <= 0
          : rested < 0 && active >= 0,
      left: after.energyDeck,
    ),
  );
}

List<CardInstance> _inPlay(ProjectedPlayerBoard board) => [
  board.leader,
  ?board.stage,
  ...board.laidCharacters,
];

Iterable<TableEffect> _movesOf(
  ProjectedPlayerBoard before,
  ProjectedPlayerBoard after, {
  required LifeMoves lives,
}) sync* {
  final seat = after.seat;
  final wasInPlay = {for (final card in _inPlay(before)) card.instanceId: card};
  final wasInHand = {
    for (final card in before.visibleHand ?? const <CardInstance>[])
      card.instanceId,
  };
  final wasTrash = {for (final card in before.trash) card.instanceId};
  // Cards that left a hidden hand.
  var played = 0;
  TablePlace origin(String id) {
    if (before.unplaced.contains(id)) return const .middle();
    if (wasInPlay.containsKey(id) || wasInHand.contains(id)) return .card(id);
    if (wasTrash.contains(id)) return .trash(seat);
    if (lives.take(id)) return .life(seat);
    if (before.visibleHand == null &&
        (before.deckCount == after.deckCount ||
            before.handCount - after.handCount > played)) {
      played++;
      return .hand(seat);
    }
    return .deck(seat);
  }

  final binned = [
    for (final card in after.trash)
      if (!wasTrash.contains(card.instanceId)) card,
  ];
  final fromHand = <CardInstance>[];
  for (final card in binned) {
    final id = card.instanceId;
    final from = origin(id);
    if (wasInPlay.containsKey(id)) {
      yield CardMoved(
        seat: seat,
        from: from,
        to: .trash(seat),
        card: wasInPlay[id],
        style: .knockedOut,
      );
    } else if (wasInHand.contains(id) || from == TablePlace.hand(seat)) {
      fromHand.add(card);
    } else {
      yield CardMoved(
        seat: seat,
        from: from,
        to: .trash(seat),
        card: card,
        turnsUp: true,
      );
    }
  }
  for (final card in fromHand) {
    final id = card.instanceId;
    yield CardMoved(
      seat: seat,
      from: wasInHand.contains(id) ? .card(id) : .hand(seat),
      to: .trash(seat),
      card: card,
      // Several at once were discarded. One was used, and does something.
      style: fromHand.length == 1 ? .shown : .plain,
      turnsUp: !wasInHand.contains(id),
    );
  }

  // Taken back from play, to where it cannot be seen any more.
  final seen = {
    for (final card in [
      ...after.trash,
      ..._inPlay(after),
      ...after.characters,
      ...?after.visibleHand,
    ])
      card.instanceId,
  };
  for (final MapEntry(key: id, value: card) in wasInPlay.entries) {
    if (seen.contains(id)) continue;
    yield CardMoved(
      seat: seat,
      from: .card(id),
      to: lives.put(id)
          ? .life(seat)
          : after.visibleHand == null && after.handCount > before.handCount
          ? .hand(seat)
          : .deck(seat),
      card: card,
    );
  }

  for (final card in [...?before.visibleHand, ...before.trash]) {
    final id = card.instanceId;
    if (seen.contains(id) || !lives.put(id)) continue;
    yield CardMoved(
      seat: seat,
      from: wasInHand.contains(id) ? .card(id) : .trash(seat),
      to: .life(seat),
      card: card,
    );
  }

  for (final id in after.unplaced) {
    // It has left where it was, and is seen to move once it has a place.
    if (!before.unplaced.contains(id)) origin(id);
  }
  for (final card in _inPlay(after)) {
    final id = card.instanceId;
    final earlier = wasInPlay[id];
    if (earlier == null) {
      yield CardMoved(
        seat: seat,
        from: origin(id),
        to: .card(id),
        card: card,
        turnsUp: !wasInHand.contains(id) && !before.unplaced.contains(id),
      );
    } else if (card.attachedEnergy > earlier.attachedEnergy) {
      yield EnergyAttached(seat: seat, to: .card(id));
    }
  }

  if (after.visibleHand case final hand?) {
    final added = [
      for (final card in hand)
        if (!wasInHand.contains(card.instanceId)) card,
    ];
    final origins = {
      for (final id in lives.lifeFirst([
        for (final card in added)
          if (!wasInPlay.containsKey(card.instanceId) &&
              !wasTrash.contains(card.instanceId))
            card.instanceId,
      ]))
        id: origin(id),
    };
    for (final card in added) {
      final from = origins[card.instanceId] ?? origin(card.instanceId);
      yield from == TablePlace.deck(seat)
          ? _drawn(seat, card)
          : CardMoved(
              seat: seat,
              from: from,
              to: .card(card.instanceId),
              card: card,
              turnsUp: true,
            );
    }
  } else {
    // Of a hidden hand, only how many cards it has got can be seen.
    final gained = after.handCount - before.handCount + played;
    final taken = lives.takeHidden(gained);
    final drawn = before.deckCount - after.deckCount;
    for (var i = 0; i < math.min(gained, taken + drawn); i++) {
      yield i < taken
          ? CardMoved(
              seat: seat,
              from: .life(seat),
              to: .hand(seat),
              card: null,
            )
          : _drawn(seat, null);
    }
    for (var i = gained; i < 0 && lives.put(); i++) {
      yield CardMoved(
        seat: seat,
        from: .hand(seat),
        to: .life(seat),
        card: null,
      );
    }
  }

  // Between two piles, no card is seen.
  for (
    var i = lives.takeHidden(after.deckCount - before.deckCount);
    i > 0;
    i--
  ) {
    yield CardMoved(seat: seat, from: .life(seat), to: .deck(seat), card: null);
  }
  while (lives.put()) {
    yield CardMoved(seat: seat, from: .deck(seat), to: .life(seat), card: null);
  }
}

/// Shows on top of [child] what happens in the match: cards that move, attacks,
/// and whose turn it is. It never takes a tap, and nothing waits for it.
class const TableEffects({
  required final TableActive active,
  required final CardCatalog catalog,
  required final Widget child,

  /// Called when a card leaves a deck for a hand, so that it is heard when it
  /// is seen, however many there are. Called once for two that leave together,
  /// and for all that are simply there.
  final VoidCallback? onDraw,

  /// What the player drags, which is drawn on top.
  final TableDrag? drag,
  super.key,
}) extends StatefulWidget {
  @override
  State<TableEffects> createState() => _TableEffectsState();
}

/// Tells when the cards of the table have moved because somebody scrolled.
Listenable? tableScrollsOf(BuildContext context) =>
    context.getInheritedWidgetOfExactType<_EffectScope>()?.table._scrolled;

/// Where [place] is on the page at the moment, if it can be seen. Not for the
/// build of a widget: the answer is from the last frame.
Rect? pageRectOf(BuildContext context, TablePlace place) {
  final table = context.getInheritedWidgetOfExactType<_EffectScope>()?.table;
  final rect = table?._rectOf(place);
  if (table == null || rect == null) return null;
  final box = table.context.findRenderObject()! as RenderBox;
  return MatrixUtils.transformRect(box.getTransformTo(null), rect);
}

class _TableEffectsState extends State<TableEffects> {
  final Map<TablePlace, _EffectAnchorState> _anchors = {};
  final ValueNotifier<int> _scrolled = ValueNotifier(0);
  final List<Widget> _running = [];

  /// Revealed cards that come when those before them have been read.
  final List<_ToRead> _nextReveals = [];

  /// Tells when the player presses anything on the table.
  final ValueNotifier<int> _presses = ValueNotifier(0);

  /// Cards that are still on their way to where they already are.
  Set<TablePlace> _arriving = const {};

  /// Cards that are drawn after a shuffle wait until it has been heard.
  static const _shuffling = Duration(milliseconds: 800);

  /// How far a heavy card has moved the table.
  final _shake = TableShake();

  /// The cards that a [MomentShow] shows in their place.
  Set<TablePlace> _held = const {};

  bool _hasOpened = false;

  @override
  void initState() {
    super.initState();
    widget.drag?._table = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasOpened) return;
    _hasOpened = true;
    if (isBeforeFirstTurn(widget.active)) {
      _showOpening();
      _tellUnfinished(null);
    }
  }

  /// Cards that do less than they say and were played in the turn [_toldIn].
  Set<String> _told = const {};
  (String matchId, int turnNumber)? _toldIn;

  /// Tells the players about each card that does less than it says.
  void _tellUnfinished(ProjectedGameState? before) {
    final now = widget.active.projectedState;
    final names = unfinishedPlayed(before, now, widget.catalog);
    if (names.isEmpty) return;
    // The next message takes the place of the last one, maybe before anybody
    // could read it. So it repeats those of the same turn.
    final told = {
      if (_toldIn == (now.matchId, now.turnNumber)) ..._told,
      ...names,
    };
    if (before != null) {
      _told = told;
      _toldIn = (now.matchId, now.turnNumber);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      RealmToasts.of(context).show(
        [
          for (final name in told)
            '$name: part of its effect does not work yet.',
        ].join('\n'),
      );
    });
  }

  void _showOpening() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _showSoon(
      openingEffects(widget.active.projectedState),
      const {},
      firstDraw: _shuffling,
      onDraw: widget.onDraw,
    );
  }

  @override
  void dispose() {
    if (widget.drag case final drag? when drag._table == this) {
      drag._table = null;
    }
    _scrolled.dispose();
    _presses.dispose();
    _shake.dispose();
    super.dispose();
  }

  Rect? _rectOf(TablePlace place) {
    if (place == const TablePlace.middle()) {
      final boards = _rectOf(const .boards());
      final leader = widget.active.bottomBoard.leader.instanceId;
      final card = _rectOf(.card(leader));
      return boards == null || card == null
          ? null
          : Rect.fromCenter(
              center: boards.center,
              width: card.width,
              height: card.height,
            );
    }
    final box = _anchors[place]?.context.findRenderObject();
    final table = context.findRenderObject();
    if (box is! RenderBox ||
        table is! RenderBox ||
        !box.attached ||
        !box.hasSize) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(table),
      Offset.zero & box.size,
    );
    // A card that has just come is still growing to its size.
    return place.isCard
        ? Rect.fromCenter(
            center: rect.center,
            width: box.size.width,
            height: box.size.height,
          )
        : rect;
  }

  @override
  void didUpdateWidget(TableEffects oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.active;
    final after = widget.active;
    _settleDrag(before, after);
    if (before.projectedState.matchId != after.projectedState.matchId) {
      // They would cover the new match.
      _running.removeWhere(
        (widget) =>
            widget is _ToRead || widget is _EnergyShow || widget is MomentShow,
      );
      _held = const {};
      _nextReveals.clear();
      if (isBeforeFirstTurn(after)) {
        _showOpening();
        _tellUnfinished(null);
      }
      return;
    }
    if (before.bottomSeat != after.bottomSeat) {
      // The table has turned, and what still flies has lost its way.
      _running.removeWhere((widget) => widget is! _TurnBanner);
      _nextReveals.clear();
      _arriving = const {};
      _held = const {};
    }
    if (!goesOnFrom(before, after)) return;
    _tellUnfinished(before.projectedState);
    final effects = [
      for (final effect in tableEffectsBetween(
        before.projectedState,
        after.projectedState,
        isWatched: after.mode == .replay,
      ))
        // Those that were missed would cover the match one after the other.
        if (effect is! CardsRevealed && effect is! EnergyMoved ||
            !before.reconnecting)
          effect,
    ];
    final isNewHand = newHandsBetween(
      before.projectedState,
      after.projectedState,
    ).isNotEmpty;
    // What was missed while the connection was gone is over.
    final onDraw = before.reconnecting ? null : widget.onDraw;
    if (MediaQuery.disableAnimationsOf(context)) {
      // A new hand is heard as a shuffle.
      if (!isNewHand && effects.any(_isDrawn)) onDraw?.call();
      // These say something that is not on the table.
      _showSoon(
        [...effects.whereType<CardsRevealed>()],
        const {},
        firstDraw: .zero,
        onDraw: null,
      );
      return;
    }
    final moments = _momentsOf(before.projectedState, effects);
    // The places as they are before this update, and those that are new after.
    final places = {
      for (final effect in effects)
        ...switch (effect) {
          CardMoved(:final from, :final to) => [from, to],
          EnergyAttached(:final seat, :final to) => [
            TablePlace.energy(seat),
            to,
          ],
          AttackEnded(:final target) => [target],
          TurnPassed() ||
          CardsRevealed() ||
          EnergyMoved() => const <TablePlace>[],
        },
    };
    final rects = {
      for (final place in places) place: ?_rectOf(place),
      for (final seat in PlayerSeat.values)
        TablePlace.life(seat): ?_rectOf(.life(seat)),
      for (final moment in moments)
        for (final place in _placesOf(moment)) place: ?_rectOf(place),
      // From where the player has let go of it.
      if (widget.drag case TableDrag(
        _isDropped: true,
        :final play?,
        :final _place?,
      ))
        TablePlace.card(play.id): _place,
    };
    _showSoon(
      effects,
      rects,
      firstDraw: isNewHand ? _shuffling : .zero,
      onDraw: onDraw,
      moments: moments,
    );
  }

  /// Ends a drag that waited for what the match says to it.
  void _settleDrag(TableActive before, TableActive after) {
    final drag = widget.drag;
    if (drag == null || !drag._isDropped) return;
    final hasGoneOn =
        before.projectedState.matchId != after.projectedState.matchId ||
        before.projectedState.sequence != after.projectedState.sequence;
    final isRefused = before.errorBanner == null && after.errorBanner != null;
    if (!hasGoneOn && !isRefused) return;
    final held = drag.held;
    final isStillInHand =
        after.bottomBoard.visibleHand?.any((c) => c.instanceId == held?.id) ??
        false;
    // When the flight from there, or the arrow of the battle, takes over.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(drag.held, held)) return;
      isRefused || isStillInHand ? drag.goBack() : drag._clear();
    });
  }

  static bool _isDrawn(TableEffect effect) =>
      effect is CardMoved && effect.isDrawn;

  /// Starts [effects] when the places to which they go are there.
  void _showSoon(
    List<TableEffect> effects,
    Map<TablePlace, Rect> before, {
    required Duration firstDraw,
    required VoidCallback? onDraw,
    List<TableMoment> moments = const [],
  }) {
    if (effects.isEmpty && moments.isEmpty) return;
    _arriving = {
      ..._arriving,
      for (final effect in effects)
        if (effect case CardMoved(:final to)) to,
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _start(effects, before, firstDraw, onDraw, moments));
    });
  }

  void _start(
    List<TableEffect> effects,
    Map<TablePlace, Rect> before,
    Duration firstDraw,
    VoidCallback? onDraw,
    List<TableMoment> moments,
  ) {
    // A hand that was put back while it was dealt.
    _running.removeWhere(
      (widget) =>
          widget is _Flight &&
          widget.move.isDrawn &&
          widget.move.to.isCard &&
          !_anchors.containsKey(widget.move.to),
    );
    // Not the middle of the page: the column beside the table is no part of it.
    final boards =
        _rectOf(const .boards()) ??
        Offset.zero & (context.findRenderObject()! as RenderBox).size;
    // The blow comes first, and then what follows from it.
    var delay = effects.any((effect) => effect is AttackEnded)
        ? const Duration(milliseconds: 180)
        : Duration.zero;
    // Both players draw at the same time.
    final draws = <PlayerSeat, Duration>{};
    final heard = <Duration>{};
    var isThereAtOnce = false;
    final shown = <TablePlace>{};
    // The boards move when the banner between them gets lower or higher, and
    // take with them the place that a card has just left.
    Rect? onBoard(PlayerSeat seat, TablePlace place) {
      final was = before[TablePlace.life(seat)];
      final now = _rectOf(.life(seat));
      return before[place]?.shift(
        was == null || now == null ? Offset.zero : now.center - was.center,
      );
    }

    final (shows: styled, :leads) = _startMoments(
      moments,
      before,
      onBoard,
      boards,
    );
    if (leads > delay) delay = leads;
    // Whoever loses Life to a heavy blow sees the card tumble.
    final isThrown =
        LookScope.of(context).momentStyle(.life) == .slam &&
        moments.any((moment) => moment.moment == .life);

    for (final effect in effects) {
      if (styled.contains(effect)) continue;
      switch (effect) {
        case CardMoved(:final seat, :final from, :final to, :final style):
          final start = style == .knockedOut
              ? onBoard(seat, from)
              : before[from] ?? _rectOf(from);
          final end = _rectOf(to) ?? before[to];
          if (start == null || end == null) {
            if (effect.isDrawn) isThereAtOnce = true;
            continue;
          }
          shown.add(to);
          final leaves = effect.isDrawn
              ? draws[seat] ?? delay + firstDraw
              : delay;
          final flight = _Flight(
            key: UniqueKey(),
            move: effect,
            isMine: seat == widget.active.bottomSeat,
            from: start,
            to: end,
            boards: boards,
            delay: leaves,
            isThrown: isThrown && from == TablePlace.life(seat),
            onStart: effect.isDrawn && heard.add(leaves) ? onDraw : null,
            definition: widget.catalog[effect.card?.cardId ?? ''],
            words: widget.catalog.words,
            onDone: _onDone,
          );
          _running.add(flight);
          if (effect.isDrawn) {
            draws[seat] = leaves + const Duration(milliseconds: 90);
          } else {
            delay += const Duration(milliseconds: 70);
          }
        case EnergyAttached(:final seat, :final to):
          final start = before[TablePlace.energy(seat)];
          final end = _rectOf(to);
          if (start == null || end == null) continue;
          _running.add(
            _FlyingEnergy(
              key: UniqueKey(),
              from: start.center,
              to: end.center,
              onDone: _onDone,
            ),
          );
        case EnergyMoved(:final seat, :final move):
          final energy = _rectOf(.energy(seat));
          if (energy == null) continue;
          final isMine = seat == widget.active.bottomSeat;
          // The one before it shows a number that is not true any more.
          _running.removeWhere(
            (widget) => widget is _EnergyShow && widget.seat == seat,
          );
          _running.add(
            _EnergyShow(
              key: UniqueKey(),
              seat: seat,
              move: move,
              boardNow: () => widget.active.projectedState.boardOf(seat),
              places: EnergyMovePlaces(
                energy: energy,
                picture: _rectOf(.energyArt(seat)),
                side: Rect.fromLTRB(
                  boards.left,
                  isMine ? boards.center.dy : boards.top,
                  boards.right,
                  isMine ? boards.bottom : boards.center.dy,
                ),
                isMine: isMine,
              ),
              deckLabel: '${widget.catalog.words.energy} deck',
              delay: effects.any((effect) => effect is TurnPassed)
                  ? _TurnBanner.fades
                  : .zero,
              onDone: _onDone,
            ),
          );
        case AttackEnded(:final seat, :final target, :final landed):
          final place = onBoard(seat, target);
          if (place == null) continue;
          _running.add(
            _Blow(
              key: UniqueKey(),
              place: place,
              landed: landed,
              onDone: _onDone,
            ),
          );
        case CardsRevealed(:final cards):
          final definitions = [
            for (final id in cards.cardIds) ?widget.catalog[id],
          ];
          if (definitions.isEmpty) continue;
          final isRevealing = _running.any((widget) => widget is _ToRead);
          final by = cards.seat == widget.active.ownSeat
              ? namelessPlayer
              : widget.active.handleOf(cards.seat);
          final isMine = cards.seat == widget.active.bottomSeat;
          final time = revealTime(cards);
          // The others start when this one is over.
          final wait = isRevealing ? Duration.zero : _beforeReveals(effects);
          final reveal = cards.reason == .trigger
              ? _TriggerReveal(
                  key: UniqueKey(),
                  card: definitions.first,
                  words: widget.catalog.words,
                  by: by,
                  isMine: isMine,
                  boards: boards,
                  from: _rectOf(
                    cards.lifeCardId == null
                        ? .hand(cards.seat)
                        : .life(cards.seat),
                  ),
                  to: _placeAfterTrigger(cards),
                  time: time,
                  delay: wait,
                  onDone: _onDone,
                )
              : _Reveal(
                  key: UniqueKey(),
                  cards: definitions,
                  words: widget.catalog.words,
                  by: by,
                  isTrashed: cards.reason == .trashed,
                  // The player goes on, and needs the table.
                  leaves: cards.reason == .trashed ? _presses : null,
                  isMine: isMine,
                  boards: boards,
                  from: switch (cards.reason) {
                    .taken || .trashed => _rectOf(.deck(cards.seat)),
                    .shown || .trigger => null,
                  },
                  to: switch (cards.reason) {
                    .taken => _rectOf(.hand(cards.seat)),
                    .trashed => _rectOf(.trash(cards.seat)),
                    .shown || .trigger => null,
                  },
                  time: time,
                  delay: wait,
                  onDone: _onDone,
                );
          isRevealing ? _nextReveals.add(reveal) : _running.add(reveal);
        case TurnPassed(:final seat, :final another):
          final active = widget.active;
          final own =
              seat == active.ownSeat ||
              active.mode == .bothSides &&
                  seat == active.projectedState.viewer.seat;
          // A short turn can end before its words are gone.
          _running.removeWhere((widget) => widget is _TurnBanner);
          _running.add(
            _TurnBanner(
              key: UniqueKey(),
              text: '${active.ownerOf(seat)} ${another ? 'extra ' : ''}turn',
              own: own,
              boards: boards,
              onDone: _onDone,
            ),
          );
      }
    }
    if (isThereAtOnce) onDraw?.call();
    // Where nothing can be seen to move, the card is simply there.
    _arriving = {
      for (final place in _arriving)
        if (shown.contains(place) || _isFlyingTo(place)) place,
    };
  }

  /// Where the card is whose trigger was used, if both players may know it.
  Rect? _placeAfterTrigger(RevealedCards cards) {
    final id = cards.lifeCardId;
    // One from the hand stays there or not, and nobody can tell.
    if (id == null) return null;
    final state = widget.active.projectedState;
    return state.findInPlay(id) != null
        ? _rectOf(.card(id))
        : state.boardOf(cards.seat).trash.any((card) => card.instanceId == id)
        ? _rectOf(.trash(cards.seat))
        : null;
  }

  bool _isFlyingTo(TablePlace place) => _running.any(
    (widget) =>
        widget is _Flight && widget.move.to == place ||
        widget is MomentShow && widget.arrivals.contains(place),
  );

  void _onDone(Widget done) {
    if (!mounted) return;
    setState(() {
      _running.removeWhere((widget) => widget.key == done.key);
      if (done is MomentShow) _keepHeld();
      if (done is _ToRead && _nextReveals.isNotEmpty) {
        _running.add(_nextReveals.removeAt(0));
      }
      _arriving = {
        for (final place in _arriving)
          if (_isFlyingTo(place)) place,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: .expand,
      children: [
        _EffectScope(
          table: this,
          arriving: _held.isEmpty ? _arriving : {..._arriving, ..._held},
          child: NotificationListener<ScrollNotification>(
            onNotification: (_) {
              _scrolled.value++;
              return false;
            },
            child: Listener(
              behavior: .translucent,
              onPointerDown: (_) => _presses.value++,
              child: ShakenTable(shake: _shake, child: widget.child),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: ClipRect(
                child: Stack(
                  fit: .expand,
                  children: [
                    ..._running,
                    if (widget.drag case final drag?) _DragLayer(drag: drag),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Puts [child] on top of what [TableEffects] shows, in the place that it has
/// below it. An attack is on the table, so its arrow must not cross a panel.
class const AboveTableEffects({required final Widget child, super.key})
    extends StatefulWidget {
  @override
  State<AboveTableEffects> createState() => _AboveTableEffectsState();
}

class _AboveTableEffectsState extends State<AboveTableEffects> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    overlayChildBuilder: (_, place) => Transform(
      transform: place.childPaintTransform,
      child: Align(
        alignment: .topLeft,
        child: SizedBox.fromSize(size: place.childSize, child: widget.child),
      ),
    ),
    child: const ClickThrough(child: SizedBox.expand()),
  );
}

/// Lets every click through to what is below [child].
///
/// [IgnorePointer] alone is not enough in an [OverlayPortal]: that one gives
/// [child] a node for screen readers, which takes the clicks on the web.
class const ClickThrough({required final Widget child, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Semantics(hitTestBehavior: .transparent, child: child),
  );
}

class const _EffectScope({
  required final _TableEffectsState table,
  required final Set<TablePlace> arriving,
  required super.child,
}) extends InheritedWidget {
  @override
  bool updateShouldNotify(_EffectScope oldWidget) =>
      !setEquals(arriving, oldWidget.arriving);
}

/// Tells [TableEffects] where [place] is. While a card is on its way there,
/// [child] cannot be seen yet.
class const EffectAnchor({
  required final TablePlace place,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<EffectAnchor> createState() => _EffectAnchorState();
}

class _EffectAnchorState extends State<EffectAnchor> {
  _TableEffectsState? _table;

  void _leave(TablePlace place) {
    if (_table?._anchors[place] == this) _table?._anchors.remove(place);
  }

  @override
  void didUpdateWidget(EffectAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.place == widget.place) return;
    _leave(oldWidget.place);
    _table?._anchors[widget.place] = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final table = context
        .dependOnInheritedWidgetOfExactType<_EffectScope>()
        ?.table;
    if (table == _table) return;
    _leave(widget.place);
    _table = table?.._anchors[widget.place] = this;
  }

  @override
  void dispose() {
    _leave(widget.place);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      WithArrival(place: widget.place, child: widget.child);
}

/// Hides the [child] while the card of [place] is on its way there.
class const WithArrival({
  required final TablePlace place,
  required final Widget child,

  /// Whether it can be touched before that.
  final bool isTouchable = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // Piles and hidden hands stay: only a card is not there yet.
    final arrives =
        place.isCard &&
        (context
                .dependOnInheritedWidgetOfExactType<_EffectScope>()
                ?.arriving
                .contains(place) ??
            false);
    return IgnorePointer(
      ignoring: arrives && !isTouchable,
      child: Opacity(opacity: arrives ? 0 : 1, child: child),
    );
  }
}

/// Plays [builder] once, and then calls [onDone].
class const _Once({
  required final Duration duration,
  required final VoidCallback onDone,
  required final Widget Function(BuildContext context, double t) builder,
  final Duration delay = Duration.zero,

  /// Called when the delay is over.
  final VoidCallback? onStart,

  /// Whether it takes as long for people who do not want things to move.
  final bool isToRead = false,

  /// Sends it to its last [leaveTime] at once, if it was there for [leastTime].
  final Listenable? leaves,
}) extends StatefulWidget {
  static const leaveTime = Duration(milliseconds: 300);

  /// So that a double click does not send away what the first one has started.
  static const leastTime = Duration(milliseconds: 900);

  @override
  State<_Once> createState() => _OnceState();
}

class _OnceState extends State<_Once> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.delay + widget.duration,
    animationBehavior: widget.isToRead ? .preserve : .normal,
  );

  bool _hasStarted = false;

  @override
  void initState() {
    super.initState();
    _controller
      ..addListener(_startWhenDue)
      ..addStatusListener((status) {
        if (status.isCompleted) widget.onDone();
      })
      ..forward();
    widget.leaves?.addListener(_leave);
  }

  void _leave() {
    final whole = _controller.duration! * _controller.value;
    final last = _controller.duration! - _Once.leaveTime;
    if (whole < widget.delay + _Once.leastTime || whole >= last) return;
    _controller.forward(
      from: last.inMicroseconds / _controller.duration!.inMicroseconds,
    );
  }

  void _startWhenDue() {
    if (_hasStarted || _controller.value < _start) return;
    _hasStarted = true;
    widget.onStart?.call();
  }

  /// The part of the whole time that is the delay.
  double get _start =>
      widget.delay.inMicroseconds / _controller.duration!.inMicroseconds;

  @override
  void dispose() {
    widget.leaves?.removeListener(_leave);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) => widget.builder(
      context,
      ((_controller.value - _start) / (1 - _start)).clamp(0, 1),
    ),
  );
}

/// How far a part of an animation is, from [begin] to [end] of the whole.
double _part(
  double t,
  double begin,
  double end, [
  Curve curve = Curves.linear,
]) => curve.transform(((t - begin) / (end - begin)).clamp(0, 1));

class const _Flight({
  required final CardMoved move,

  /// Whether the card belongs to the side at the bottom of the table.
  required final bool isMine,
  required final Rect from,
  required final Rect to,

  /// Where both boards are: a card that is shown stops in their middle.
  required final Rect boards,
  required final Duration delay,
  required final CardDefinition? definition,
  required final GameWords words,
  required final ValueChanged<Widget> onDone,
  required final VoidCallback? onStart,

  /// Whether it tumbles on its way.
  final bool isThrown = false,
  super.key,
}) extends StatelessWidget {
  static const shownTime = Duration(milliseconds: 1050);

  /// The width of a card that is as large as it can be in [place].
  static double _widthIn(Rect place) =>
      math.max(18, math.min(place.width, place.height / BoardCardTile.ratio));

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final large = math.min(
      220,
      math.min(screen.width * 0.42, screen.height * 0.5 / BoardCardTile.ratio),
    );
    final start = _widthIn(from);
    final end = _widthIn(to);
    final tileWidth = switch (move.style) {
      .shown => large.toDouble(),
      _ => math.max(start, end),
    };
    final card = move.card;
    final face = definition == null || card == null
        ? null
        : BoardCardTile(
            definition: definition!,
            words: words,
            instance: card,
            width: tileWidth,
          );
    final back = CardBackTile(
      isMine: isMine,
      width: tileWidth,
      height: BoardCardTile.heightFor(tileWidth),
    );
    final danger = context.colors.danger;
    return _Once(
      delay: delay,
      onStart: onStart,
      duration: switch (move.style) {
        .plain => Duration(milliseconds: isThrown ? 640 : 340),
        .shown => shownTime,
        .knockedOut => const Duration(milliseconds: 520),
      },
      onDone: () => onDone(this),
      builder: (context, t) {
        final double width;
        final Offset center;
        var opacity = 1.0;
        var red = 0.0;
        // From -1, its back, to 1, its face.
        var turn = 1.0;
        switch (move.style) {
          case .plain:
            final p = Curves.easeInOutCubic.transform(t);
            width = start + (end - start) * p;
            center = Offset.lerp(from.center, to.center, p)!;
            if (move.turnsUp) turn = _part(t, 0.15, 0.75) * 2 - 1;
          case .shown:
            final up = _part(t, 0, 0.25, Curves.easeOutCubic);
            final off = _part(t, 0.78, 1, Curves.easeInCubic);
            width = start + (large - start) * up - (large - end) * off;
            center = Offset.lerp(
              Offset.lerp(from.center, boards.center, up),
              to.center,
              off,
            )!;
            if (move.turnsUp) turn = _part(t, 0.02, 0.18) * 2 - 1;
          case .knockedOut:
            final off = _part(t, 0.5, 1, Curves.easeInCubic);
            final shake = 1 - _part(t, 0, 0.5);
            width = start + (end - start) * off;
            center =
                Offset.lerp(from.center, to.center, off)! +
                Offset(math.sin(t * math.pi * 12) * 7 * shake, 0);
            red = 0.5 * (1 - off);
            opacity = 1 - 0.4 * off;
        }
        if (move.card == null) turn = -1;
        final visible = turn >= 0 ? face ?? back : back;
        return Stack(
          children: [
            Positioned.fromRect(
              rect: Rect.fromCenter(
                center: center,
                width: width,
                height: width * BoardCardTile.ratio,
              ),
              child: Opacity(
                opacity: opacity,
                child: FittedBox(
                  child: Transform(
                    alignment: .center,
                    transform: isThrown
                        ? (Matrix4.rotationZ(
                            2 * math.pi * Curves.easeOut.transform(t),
                          )..scaleByDouble(math.max(0.05, turn.abs()), 1, 1, 1))
                        : Matrix4.diagonal3Values(
                            math.max(0.05, turn.abs()),
                            1,
                            1,
                          ),
                    child: DecoratedBox(
                      position: .foreground,
                      decoration: BoxDecoration(
                        color: danger.withValues(alpha: red),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: visible,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class const _FlyingEnergy({
  required final Offset from,
  required final Offset to,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _Once(
    duration: const Duration(milliseconds: 420),
    onDone: () => onDone(this),
    builder: (context, t) {
      final p = _part(t, 0, 0.75, Curves.easeInOutCubic);
      final size = 26 + 30 * _part(t, 0.75, 1);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: Rect.fromCenter(
              center: Offset.lerp(from, to, p)!,
              width: size,
              height: size,
            ),
            child: Opacity(
              opacity: 1 - _part(t, 0.75, 1),
              child: EnergyToken(active: true, size: size),
            ),
          ),
        ],
      );
    },
  );
}

/// Energy that comes out of its deck or goes back, as the player chose to see it.
class const _EnergyShow({
  required final PlayerSeat seat,
  required final EnergyMove move,
  required final EnergyMovePlaces places,

  /// The player can use some of it while this is shown.
  required final ValueGetter<ProjectedPlayerBoard> boardNow,
  required final String deckLabel,
  required final Duration delay,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final PlayerLook(energyMoves: style, energyGiving: look) = LookScope.of(
      context,
    );
    return _Once(
      delay: delay,
      duration: EnergyMovePainter.timeOf(style),
      onDone: () => onDone(this),
      builder: (context, t) {
        final board = boardNow();
        final attached = _inPlay(board)
            .fold(0, (sum, card) => sum + card.attachedEnergy);
        return Positioned.fill(
          child: CustomPaint(
            painter: EnergyMovePainter(
              style: style,
              move: move,
              active: board.activeEnergy,
              total: board.activeEnergy + board.restedEnergy + attached,
              places: places,
              look: look,
              deckLabel: deckLabel,
              progress: t,
            ),
          ),
        );
      },
    );
  }
}

/// A ring that bursts where an attack landed, or a shield where it did not.
class const _Blow({
  required final Rect place,
  required final bool landed,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = landed ? colors.danger : colors.leaf;
    return _Once(
      duration: const Duration(milliseconds: 480),
      onDone: () => onDone(this),
      builder: (context, t) {
        final p = Curves.easeOutCubic.transform(t);
        final size = place.shortestSide * (landed ? 0.4 + p : 0.8);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: Rect.fromCenter(
                center: place.center,
                width: size,
                height: size,
              ),
              child: Opacity(
                opacity: 1 - _part(t, 0.4, 1),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: color.withValues(alpha: 0.25),
                    border: Border.all(
                      color: color,
                      width: landed ? 10 * (1 - p) + 2 : 3,
                    ),
                  ),
                  child: Icon(
                    landed ? RealmIcons.sword : RealmIcons.shieldCheck,
                    size: place.shortestSide * 0.4,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Whose turn starts, in large letters on a dark band across both boards, through
/// which the cards can only just be seen. The band opens while the letters land
/// from close up. They stay for a moment, and fade away towards the player.
class const _TurnBanner({
  required final String text,
  required final bool own,

  /// Where both boards are.
  required final Rect boards,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends StatelessWidget {
  static const time = Duration(milliseconds: 1600);

  /// When it starts to fade away.
  static final Duration fades = time * _fadesAt;
  static const _fadesAt = 0.72;

  @override
  Widget build(BuildContext context) {
    final size = math
        .min(boards.width * 0.17, boards.height * 0.3)
        .clamp(44, 150)
        .toDouble();
    final color = own ? BannerColors.own : BannerColors.other;
    final edge = BannerEdge(color: color, height: math.max(2, size * 0.025));
    final band = SizedBox(
      key: const ValueKey('corsair_turn_band'),
      height: size * 1.6,
      child: ColoredBox(
        color: BannerColors.sheet,
        child: Column(
          mainAxisAlignment: .spaceBetween,
          crossAxisAlignment: .stretch,
          children: [edge, edge],
        ),
      ),
    );
    final letters = BannerLetters(text: text, color: color, size: size);
    return _Once(
      duration: time,
      onDone: () => onDone(this),
      builder: (context, t) => Positioned.fromRect(
        rect: boards,
        child: Opacity(
          opacity: _part(t, 0, 0.14) - _part(t, _fadesAt, 1),
          child: Stack(
            fit: .expand,
            children: [
              Center(
                child: Transform.scale(
                  scaleY: _part(t, 0, 0.16, Curves.easeOutCubic),
                  child: band,
                ),
              ),
              Transform.scale(
                scale:
                    1.7 -
                    0.7 * _part(t, 0, 0.2, Curves.easeOutCubic) +
                    0.15 * _part(t, _fadesAt, 1, Curves.easeIn),
                child: Center(
                  child: FittedBox(
                    fit: .scaleDown,
                    child: Padding(
                      // Room for the outline, also of a long name.
                      padding: EdgeInsets.symmetric(horizontal: size * 0.35),
                      child: letters,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The arrow of the battle that goes on, if there is one. It has the place of
/// this in a [Stack] on the table, so that something else can be on top of it.
/// Below it is nothing that [TableEffects] shows.
class const BattleArrow({required final TableActive active, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final table = context
        .dependOnInheritedWidgetOfExactType<_EffectScope>()
        ?.table;
    final battle = active.projectedState.battle;
    if (table == null || battle == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ClipRect(
          child: _AttackLine(
            key: ValueKey(
              '${battle.attackerInstanceId}>${battle.targetInstanceId}',
            ),
            table: table,
            battle: battle,
          ),
        ),
      ),
    );
  }
}

/// An arrow from the attacker to its target, for as long as the battle goes on.
class const _AttackLine({
  required final _TableEffectsState table,
  required final ActiveBattle battle,
  super.key,
}) extends StatefulWidget {
  @override
  State<_AttackLine> createState() => _AttackLineState();
}

class _AttackLineState extends State<_AttackLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Whoever has dragged the arrow there does not have to see it grow.
    final isThere =
        widget.table.widget.drag?.attack?.id ==
        widget.battle.attackerInstanceId;
    if (isThere || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Where the card [id] is, seen from the arrow.
  Rect? _rectOf(String id) {
    final (table, own) = (
      widget.table.context.findRenderObject(),
      context.findRenderObject(),
    );
    return own is RenderBox
        ? widget.table
              ._rectOf(.card(id))
              ?.shift(-own.localToGlobal(.zero, ancestor: table))
        : null;
  }

  @override
  Widget build(BuildContext context) => AttackArrow(
    from: () => _rectOf(widget.battle.attackerInstanceId),
    to: () => _rectOf(widget.battle.targetInstanceId),
    progress: _controller,
    moves: widget.table._scrolled,
    isMine: widget.battle.attackerSeat == widget.table.widget.active.bottomSeat,
  );
}
