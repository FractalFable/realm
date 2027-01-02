import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/revealed_cards.dart';
import '../cubit/table_state.dart';
import '../table_changes.dart';
import 'ability_labels.dart';
import 'card_picker.dart';
import 'card_tile.dart';
import 'moment_events.dart';
import 'table_zones.dart';

part 'card_reveal.dart';
part 'numbers_seen.dart';
part 'piles_seen.dart';
part 'table_drag.dart';
part 'table_flights.dart';
part 'table_moments.dart';
part 'trigger_reveal.dart';
part 'turn_start.dart';

/// Shows on top of [child] what happens in the match: cards that move, attacks,
/// and whose turn it is. It never takes a tap. Who waits for it gets to know with
/// [onShowing] when it is over.
class const TableEffects({
  required final TableActive active,
  required final CardCatalog catalog,
  required final Widget child,

  /// Called when a card leaves a deck for a hand, so that it is heard when it
  /// is seen, however many there are. Called once for two that leave together,
  /// and for all that are simply there.
  final VoidCallback? onDraw,

  /// Called when it shows something else than before.
  final ValueChanged<TableShowing>? onShowing,

  /// Called with whether it shows how a turn starts, which it does not where
  /// animations are off or once it is gone.
  final ValueChanged<bool>? onShowsTurnStarts,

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

  /// Those of [_arriving] that are about to land, so that their hand has made
  /// room for them.
  Set<TablePlace> _landing = const {};

  /// How long before a card lands its hand makes room for it.
  static const _roomTime = Duration(milliseconds: 200);

  /// Cards that the table does not show yet in the pile to which they go, or
  /// still in the one that they leave.
  List<_PileCard> _onTheirWay = const [];

  /// Cards whose numbers have changed, which was not seen yet.
  List<_OldNumbers> _oldNumbers = const [];

  /// Cards that are drawn after a shuffle wait until it has been heard.
  static const _shuffling = Duration(milliseconds: 800);

  /// How far a heavy card has moved the table.
  final _shake = TableShake();

  /// The cards that a [MomentShow] shows in their place.
  Set<TablePlace> _held = const {};

  /// How the turn starts, until all of that was seen.
  _TurnStart? _turnStart;

  /// What belongs to [_turnStart] in [_running].
  final Set<Key> _startKeys = {};

  /// What [TableEffects.onShowing] has told.
  TableShowing _told = .nothing;

  /// Something starts after this frame.
  bool _isAboutToShow = false;

  /// Where the cards were that an effect plays, while their player is asked
  /// where they go. One from the hand has no place there any more.
  final Map<String, TablePlace> _origins = {};
  final Map<TablePlace, Rect> _lastInHand = {};

  bool _hasOpened = false;

  @override
  void initState() {
    super.initState();
    widget.drag?._table = this;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.onShowsTurnStarts?.call(!MediaQuery.disableAnimationsOf(context));
    if (_hasOpened) return;
    _hasOpened = true;
    if (isBeforeFirstTurn(widget.active)) {
      _showOpening();
      _tellUnfinished(null);
    }
  }

  /// Tells who waits what is shown now.
  void _tellShowing() {
    if (widget.onShowing == null) return;
    final now = _turnStart != null
        ? TableShowing.turnStart
        : _running.isEmpty && _nextReveals.isEmpty && !_isAboutToShow
        ? TableShowing.nothing
        : TableShowing.moves;
    final active = widget.active;
    // A new state of the match may not know it.
    final isKnown =
        !active.isPlaying || active.isTurnStarting == (now == .turnStart);
    if (now == _told && isKnown) return;
    _told = now;
    widget.onShowing!(now);
  }

  /// The match has gone on, so what is left of the start of the turn is over.
  void _endTurnStart() {
    if (_turnStart == null) return;
    _running.removeWhere(
      (widget) => widget is! _TurnBanner && _startKeys.contains(widget.key),
    );
    _startKeys.clear();
    _turnStart = null;
    _arriving = {
      for (final place in _arriving)
        if (_isFlyingTo(place)) place,
    };
  }

  /// Cards that do less than they say and were played in the turn [_unfinishedIn].
  Set<String> _unfinished = const {};
  (String matchId, int turnNumber)? _unfinishedIn;

  /// Tells the players about each card that does less than it says.
  void _tellUnfinished(ProjectedGameState? before) {
    final now = widget.active.projectedState;
    final names = unfinishedPlayed(before, now, widget.catalog);
    if (names.isEmpty) return;
    // The next message takes the place of the last one, maybe before anybody
    // could read it. So it repeats those of the same turn.
    final told = {
      if (_unfinishedIn == (now.matchId, now.turnNumber)) ..._unfinished,
      ...names,
    };
    if (before != null) {
      _unfinished = told;
      _unfinishedIn = (now.matchId, now.turnNumber);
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
    widget.onShowsTurnStarts?.call(false);
    // Nobody waits for a table that is gone. While it goes, nothing may change.
    if (_told != .nothing || widget.active.isTurnStarting) {
      unawaited(Future.microtask(() => widget.onShowing?.call(.nothing)));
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tellShowing();
    });
    if (before.projectedState.matchId != after.projectedState.matchId) {
      // They would cover the new match.
      _running.removeWhere(
        (widget) =>
            widget is _ToRead || widget is _EnergyShow || widget is MomentShow,
      );
      _held = const {};
      _nextReveals.clear();
      _onTheirWay = const [];
      _oldNumbers = const [];
      _endTurnStart();
      _origins.clear();
      _lastInHand.clear();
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
      _endTurnStart();
      _arriving = const {};
      _held = const {};
    }
    if (!goesOnFrom(before, after)) {
      // Somebody looks at another place of a replay.
      if (before.projectedState.sequence != after.projectedState.sequence) {
        _onTheirWay = const [];
        _oldNumbers = const [];
      }
      return;
    }
    _endTurnStart();
    _tellUnfinished(before.projectedState);
    final effects = [
      for (final effect in tableEffectsBetween(
        before.projectedState,
        after.projectedState,
        isWatched: after.mode == .replay,
        origins: _origins,
      ))
        // Those that were missed would cover the match one after the other.
        if (effect is! CardsRevealed && effect is! EnergyMoved ||
            !before.reconnecting)
          effect,
    ];
    for (final MapEntry(key: id, value: place) in _origins.entries) {
      if (before.projectedState.findInPlay(id) != null) continue;
      if (place != TablePlace.card(id)) continue;
      if (_rectOf(place) case final rect?) _lastInHand[place] = rect;
    }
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
      final reveals = [...effects.whereType<CardsRevealed>()];
      _showSoon(
        reveals,
        const {},
        firstDraw: .zero,
        onDraw: null,
        piles: _pileCardsBetween(
          before.projectedState,
          after.projectedState,
          reveals,
        ),
      );
      return;
    }
    _turnStart = _TurnStart.between(before, after);
    _oldNumbers = [
      for (final old in _oldNumbers)
        if (!old.isOver(before.projectedState, after.projectedState)) old,
      ..._OldNumbers.between(
        before.projectedState,
        after.projectedState,
        widget.catalog,
      ),
    ];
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
      for (final effect in effects)
        if (effect case CardMoved(:final from, :final to) when from == to)
          from: ?_lastInHand[from],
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
      used: usedBetween(before.projectedState, after.projectedState),
      piles: _pileCardsBetween(
        before.projectedState,
        after.projectedState,
        effects,
      ),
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
    Set<String> used = const {},
    List<_PileCard> piles = const [],
  }) {
    if (effects.isEmpty && moments.isEmpty && _turnStart == null) {
      _keepOldNumbers();
      return;
    }
    _isAboutToShow = true;
    _arriving = {
      ..._arriving,
      for (final effect in effects)
        if (effect case CardMoved(:final to)) to,
    };
    _onTheirWay = [..._onTheirWay, ...piles];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _isAboutToShow = false;
      setState(() {
        _start(effects, before, firstDraw, onDraw, moments, used);
        _keepOldNumbers(hasStarted: true);
        // Where nothing can be seen to move, the card is simply there.
        _onTheirWay = [
          for (final card in _onTheirWay)
            if (card.shownBy != null || !piles.contains(card)) card,
        ];
      });
      _tellShowing();
    });
  }

  void _start(
    List<TableEffect> effects,
    Map<TablePlace, Rect> before,
    Duration firstDraw,
    VoidCallback? onDraw,
    List<TableMoment> moments,
    Set<String> used,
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
    // Each player draws one card after the other, both at the same time.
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

    final turn = _turnStart;
    bool isCause(TableEffect effect) => switch (effect) {
      AttackEnded() => true,
      CardMoved(:final from, :final card, :final seat) =>
        used.contains(card?.instanceId) ||
            effects.any(
              (ended) =>
                  ended is AttackEnded &&
                  (ended.target == from || from == TablePlace.life(seat)),
            ),
      _ => false,
    };
    final shownByMoment = {for (final moment in moments) ...moment.shows};
    // What a card does comes once it is there, and a trigger once it was read.
    final trigger = effects
        .whereType<CardsRevealed>()
        .where((effect) => effect.cards.reason == .trigger)
        .fold(Duration.zero, (sum, effect) => sum + revealTime(effect.cards));
    final (shows: styled, :leads, :named, :ends) = _startMoments(
      [
        for (final moment in moments)
          if (!moment.isInNewTurn) moment,
      ],
      before,
      onBoard,
      boards,
      arrivals: {
        for (final effect in effects)
          if (effect case CardMoved(:final to, style: .plain)
              when to.isCard &&
                  isCause(effect) &&
                  !shownByMoment.contains(effect))
            to: _Flight.plainTime,
      },
      trigger: trigger,
    );
    if (leads > delay) delay = leads;
    // First what a card or a player does, and then what comes of it: the name of
    // the effect, the cards that it moves or shows, and last what is drawn.
    Duration later(Duration a, Duration b) => a > b ? a : b;
    final wait = later(
      // What belongs to the old turn does not wait for the words of the new one.
      beforeReveals([
        for (final effect in effects)
          if (turn == null || effect is! TurnPassed) effect,
      ]),
      named,
    );
    var results = later(delay, later(named, trigger));
    final read = effects
        .whereType<CardsRevealed>()
        .where((effect) => effect.cards.reason == .shown && !effect.isInNewTurn)
        .fold(Duration.zero, (sum, effect) => sum + revealTime(effect.cards));
    // A used card is large in the middle before it does something, and so is one
    // that was thrown away for it.
    bool isShown(TableEffect effect) =>
        effect is CardMoved &&
        effect.style.largeTime > .zero &&
        !styled.contains(effect);
    final shownAfter = timeOfLargest(
      effects.where((effect) => isShown(effect) && !isCause(effect)),
    );
    if (effects.any((effect) => isShown(effect) && isCause(effect))) {
      results = later(results, delay + shownCardTime);
    }
    final outcome = [
      results,
      if (shownAfter > .zero) results + shownAfter,
      if (read > .zero) wait + read,
    ].reduce(later);
    final times = turn == null
        ? null
        : _timesOf(
            turn,
            effects,
            [
              ends,
              // What is revealed or gained before the new turn.
              effects
                  .whereType<CardsRevealed>()
                  .where((effect) => !effect.isInNewTurn)
                  .fold(
                    Duration.zero,
                    (end, effect) =>
                        (end == .zero ? wait : end) + revealTime(effect.cards),
                  ),
              if (effects.any(
                (effect) => effect is EnergyMoved && effect.seat != turn.seat,
              ))
                outcome +
                    EnergyMovePainter.timeOf(LookScope.of(context).energyMoves),
            ].reduce(later),
            delay: results,
            firstDraw: firstDraw,
          );
    // When an effect is seen, and those of the played [cards] that come first.
    Duration seenAfter(Set<String>? cards) {
      bool isOne(CardInstance? card) =>
          cards == null || cards.contains(card?.instanceId);
      return [
        outcome,
        for (final effect in effects)
          if (effect case CardMoved(:final to, :final card, isDrawn: false)
              when to.isCard && isOne(card) && !styled.contains(effect))
            (isCause(effect) ? delay : results) + _Flight.plainTime,
        if (moments.any(
          (moment) => moment.moment == .play && isOne(moment.card),
        ))
          ends,
      ].reduce(later);
    }

    final returned = [
      for (final effect in effects)
        if (effect case CardMoved(style: .returned)) effect,
    ];

    var isRevealingLater = false;
    // Whoever loses Life to a heavy blow sees the card tumble.
    final isThrown =
        LookScope.of(context).momentStyle(.life) == .slam &&
        moments.any((moment) => moment.moment == .life);

    // Cards that were looked for go to the hand from the middle.
    final taken = {
      for (final CardsRevealed(:cards) in effects.whereType<CardsRevealed>())
        if (cards.reason == .taken) cards.seat: cards.cardIds.length,
    };

    // When the last card has come from a deck.
    var inHand = Duration.zero;
    for (final effect in effects) {
      if (styled.contains(effect)) continue;
      switch (effect) {
        case CardMoved(:final seat, :final to, isDrawn: true)
            when to == TablePlace.hand(seat) && (taken[seat] ?? 0) > 0:
          taken[seat] = taken[seat]! - 1;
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
          final isToHand = _isInHand(to);
          final isOfTurn =
              times != null && effect.isDrawn && seat == turn!.seat;
          final leaves = effect.isDrawn
              ? draws[seat] ?? (isOfTurn ? times.draw : outcome + firstDraw)
              : isCause(effect)
              ? delay
              : results;
          if (effect.isDrawn) {
            inHand = later(inHand, leaves + _Flight.plainTime);
          }
          final isHeard = effect.isDrawn && heard.add(leaves);
          final flight = _Flight(
            key: UniqueKey(),
            move: effect,
            isMine: seat == widget.active.bottomSeat,
            from: start,
            to: end,
            toNow: isToHand ? () => _rectOf(to) : null,
            boards: boards,
            delay: leaves,
            inRow: style == .returned
                ? (returned.indexOf(effect), returned.length)
                : (0, 1),
            isThrown: isThrown && from == TablePlace.life(seat),
            onStart: (flight) {
              _hasBegun(flight.key!);
              if (isHeard) onDraw?.call();
            },
            definition: widget.catalog[effect.card?.cardId ?? ''],
            words: widget.catalog.words,
            onDone: _onDone,
          );
          _running.add(flight);
          _showsPileCards(effect, flight);
          if (isOfTurn) _startKeys.add(flight.key!);
          if (isToHand) {
            final room = _roomFor(to, leaves + flight.duration);
            _running.add(room);
            if (isOfTurn) _startKeys.add(room.key!);
          }
          if (effect.isDrawn) {
            draws[seat] = leaves + const Duration(milliseconds: 90);
          } else if (isCause(effect)) {
            delay += const Duration(milliseconds: 70);
          } else {
            results += const Duration(milliseconds: 70);
          }
        case EnergyAttached(:final seat, :final to):
          final start = before[TablePlace.energy(seat)];
          final end = _rectOf(to);
          if (start == null || end == null) continue;
          // Energy that an effect gives waits for the cards that it plays.
          final old = _oldNumbers
              .where((old) => old.shownBy == null && to == .card(old.id))
              .firstOrNull;
          final energy = _FlyingEnergy(
            key: UniqueKey(),
            from: start.center,
            to: end.center,
            delay: old == null ? .zero : seenAfter(old.waitsFor),
            onDone: _onDone,
          );
          _running.add(energy);
          old?.shownBy = energy.key;
        case EnergyMoved(:final seat, :final move):
          final energy = _rectOf(.energy(seat));
          if (energy == null) continue;
          final isMine = seat == widget.active.bottomSeat;
          // The one before it shows a number that is not true any more.
          _running.removeWhere(
            (widget) => widget is _EnergyShow && widget.seat == seat,
          );
          final isOfTurn = times != null && seat == turn!.seat;
          final key = UniqueKey();
          if (isOfTurn) _startKeys.add(key);
          _running.add(
            _EnergyShow(
              key: key,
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
              delay: isOfTurn
                  ? times.energy
                  : turn == null &&
                        effects.any((effect) => effect is TurnPassed)
                  ? _TurnBanner.fades
                  : outcome,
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
        case CardsRevealed(:final cards, :final isInNewTurn, :final isRest):
          final definitions = [
            for (final id in cards.cardIds) ?widget.catalog[id],
          ];
          if (definitions.isEmpty) continue;
          final isLater = times != null && isInNewTurn;
          final isRevealing = isLater
              ? isRevealingLater
              : _running.any((widget) => widget is _ToRead);
          isRevealingLater |= isLater;
          final by = cards.seat == widget.active.ownSeat
              ? namelessPlayer
              : widget.active.handleOf(cards.seat);
          final isMine = cards.seat == widget.active.bottomSeat;
          final time = revealTime(cards);
          // The others start when this one is over.
          final delay = isRevealing
              ? Duration.zero
              : isLater
              ? times.end
              : cards.reason == .trigger && turn == null
              ? beforeReveals(effects)
              : isRest
              ? later(wait, inHand)
              : wait;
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
                  delay: delay,
                  onStart: (reveal) => _hasBegun(reveal.key!),
                  onDone: _onDone,
                )
              : _Reveal(
                  key: UniqueKey(),
                  cards: definitions,
                  words: widget.catalog.words,
                  by: by,
                  isTrashed: cards.reason.isTrashed,
                  isAtRandom: cards.reason == .trashedAtRandom,
                  // The player goes on, and needs the table.
                  leaves: cards.reason.isTrashed ? _presses : null,
                  isMine: isMine,
                  boards: boards,
                  from: switch (cards.reason) {
                    .taken || .trashed => _rectOf(.deck(cards.seat)),
                    .trashedAtRandom => _rectOf(.hand(cards.seat)),
                    .shown || .trigger => null,
                  },
                  to: switch (cards.reason) {
                    .taken => _rectOf(.hand(cards.seat)),
                    .trashed || .trashedAtRandom => _rectOf(.trash(cards.seat)),
                    .shown || .trigger => null,
                  },
                  time: time,
                  delay: delay,
                  onStart: (reveal) {
                    _hasBegun(reveal.key!);
                    if (cards.reason == .taken) onDraw?.call();
                  },
                  onDone: _onDone,
                );
          _showsPileCards(effect, reveal);
          isRevealing ? _nextReveals.add(reveal) : _running.add(reveal);
        case TurnPassed(:final seat, :final another):
          final active = widget.active;
          final own =
              seat == active.ownSeat ||
              active.mode == .bothSides &&
                  seat == active.projectedState.viewer.seat;
          // A short turn can end before its words are gone.
          _running.removeWhere((widget) => widget is _TurnBanner);
          final key = UniqueKey();
          if (times != null) _startKeys.add(key);
          _running.add(
            _TurnBanner(
              key: key,
              delay: times?.banner ?? .zero,
              text: '${active.ownerOf(seat)} ${another ? 'extra ' : ''}turn',
              own: own,
              boards: boards,
              onDone: _onDone,
            ),
          );
      }
    }
    if (times != null) {
      for (final (at, then) in [
        (times.ready, () => turn!._isReady = true),
        (times.energy, () => turn!._hasEnergy = true),
      ]) {
        final cue = _Cue(
          key: UniqueKey(),
          delay: at,
          onDone: (cue) {
            then();
            _onDone(cue);
          },
        );
        _startKeys.add(cue.key!);
        _running.add(cue);
      }
      _startMoments(
        [
          for (final moment in moments)
            if (moment.isInNewTurn) moment,
        ],
        before,
        onBoard,
        boards,
        from: times.end,
      );
    }
    _holdNumbers(seenAfter);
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

  /// Whether [place] is that of a card in a hand that can be seen.
  bool _isInHand(TablePlace place) => PlayerSeat.values.any(
    (seat) =>
        widget.active.projectedState
            .boardOf(seat)
            .visibleHand
            ?.any((card) => TablePlace.card(card.instanceId) == place) ??
        false,
  );

  /// Lets the hand make room at [place] shortly before its card [lands].
  Widget _roomFor(TablePlace place, Duration lands) => _Cue(
    key: UniqueKey(),
    delay: lands > _roomTime * 2 ? lands - _roomTime : lands * 0.5,
    onDone: (cue) {
      if (_arriving.contains(place)) _landing = {..._landing, place};
      _onDone(cue);
    },
  );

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
      if (!_running.any((widget) => _startKeys.contains(widget.key))) {
        _startKeys.clear();
        _turnStart = null;
      }
    });
    _tellShowing();
  }

  @override
  Widget build(BuildContext context) {
    _keepPileCards();
    _keepOldNumbers();
    _landing = _landing.intersection(_arriving);
    return Stack(
      fit: .expand,
      children: [
        _EffectScope(
          table: this,
          arriving: _held.isEmpty ? _arriving : {..._arriving, ..._held},
          withoutRoom: _arriving.difference(_landing),
          onTheirWay: _onTheirWay,
          oldNumbers: _oldNumbers,
          start: _turnStart,
          startStep: switch (_turnStart) {
            null => 0,
            final start =>
              1 + (start._isReady ? 1 : 0) + (start._hasEnergy ? 1 : 0),
          },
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

  /// Those of [arriving] for which their hand has no room yet.
  required final Set<TablePlace> withoutRoom,
  required final List<_PileCard> onTheirWay,
  required final List<_OldNumbers> oldNumbers,
  required final _TurnStart? start,

  /// How far [start] has come.
  required final int startStep,
  required super.child,
}) extends InheritedWidget {
  static _TurnStart? startOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_EffectScope>()?.start;

  @override
  bool updateShouldNotify(_EffectScope oldWidget) =>
      !setEquals(arriving, oldWidget.arriving) ||
      !setEquals(withoutRoom, oldWidget.withoutRoom) ||
      !listEquals(onTheirWay, oldWidget.onTheirWay) ||
      !listEquals(oldNumbers, oldWidget.oldNumbers) ||
      start != oldWidget.start ||
      startStep != oldWidget.startStep;
}

/// Those of the cards [ids] of a hand that are still on their way to it, so that
/// it makes no room for them yet.
Set<String> comingToHand(BuildContext context, Iterable<String> ids) {
  final scope = context.dependOnInheritedWidgetOfExactType<_EffectScope>();
  return {
    if (scope != null)
      for (final id in ids)
        if (scope.withoutRoom.contains(TablePlace.card(id))) id,
  };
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

  // What flies asks for the place while the table is built, and must not find
  // one that has just gone.
  @override
  void deactivate() {
    _leave(widget.place);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _table?._anchors[widget.place] = this;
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
