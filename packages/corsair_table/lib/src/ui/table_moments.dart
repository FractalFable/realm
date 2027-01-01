part of 'table_effects.dart';

/// Starts a [MomentShow] for what cards do, where the player has chosen a style.
extension on _TableEffectsState {
  PlayerLook get _look => LookScope.of(context);

  List<TableMoment> _momentsOf(
    ProjectedGameState before,
    List<TableEffect> effects,
  ) => _look.moments.isEmpty
      ? const []
      : momentsBetween(
          before,
          widget.active.projectedState,
          effects: effects,
          catalog: widget.catalog,
          styleOf: _look.momentStyle,
        );

  Iterable<TablePlace> _placesOf(TableMoment moment) => [
    ?moment.from,
    ?moment.to,
    if (moment.card case final card?) .card(card.instanceId),
    for (final hit in moment.hits) ...[.card(hit.card.instanceId), ?hit.goesTo],
  ];

  /// Starts what can be shown, one after the other. Says what need not be shown
  /// any more, when what follows from a blow can begin, when the last name of an
  /// effect was read, and when all of it is over. Nothing begins before [from],
  /// what a card does not before it is there ([arrivals]), and what a [trigger]
  /// does not before that was read.
  ({Set<TableEffect> shows, Duration leads, Duration named, Duration ends})
  _startMoments(
    List<TableMoment> moments,
    Map<TablePlace, Rect> before,
    Rect? Function(PlayerSeat seat, TablePlace place) onBoard,
    Rect boards, {
    Duration from = Duration.zero,
    Map<TablePlace, Duration> arrivals = const {},
    Duration trigger = Duration.zero,
  }) {
    final shows = <TableEffect>{};
    var at = from;
    // When each card is free for what comes next.
    final ends = {...arrivals};
    final starts = <_MomentStart>[];
    var leads = Duration.zero;
    var named = Duration.zero;
    var last = Duration.zero;
    for (final moment in moments) {
      if (!moment.isCause && trigger > at) at = trigger;
      final show = _showOf(moment, before, onBoard, boards, (cards) {
        final free = cards.map((card) => ends[card]).nonNulls;
        return (
          delay: free.fold(at, (latest, end) => end > latest ? end : latest),
          waits: free.isNotEmpty,
        );
      });
      if (show == null) continue;
      starts.add(show);
      shows.addAll(moment.shows);
      for (final effect in moment.shows) {
        _showsPileCards(effect, show.widget);
      }
      for (final hit in moment.hits) {
        if (hit.after != null) {
          _showsNumbers(hit.card.instanceId, show.widget);
        }
      }
      at = show.widget.delay + show.leads;
      final end = show.widget.delay + show.duration;
      for (final card in show.cards) {
        ends[card] = end;
      }
      if (end > last) last = end;
      if (moment.moment == .effect) named = end;
      if (moment.moment == .event) named = at;
      // The card of the Life goes when the Leader was hit.
      if (moment.moment == .life) leads = at;
    }
    starts
      ..forEach(_cutShort)
      ..forEach((start) {
        final MomentShow(:delay, :arrivals) = start.widget;
        _running.addAll([
          start.widget,
          for (final place in arrivals)
            if (_isInHand(place)) _roomFor(place, delay + start.duration),
        ]);
      });
    return (shows: shows, leads: leads, named: named, ends: last);
  }

  /// Ends what still shows a card in the way it was before.
  void _cutShort(_MomentStart next) {
    _running.removeWhere(
      (widget) =>
          widget is MomentShow &&
          (widget.holds.any(next.cards.contains) ||
              widget.arrivals.any(next.cards.contains)),
    );
    _keepHeld();
  }

  /// Hides on the table only what is still shown by something else.
  void _keepHeld() {
    final shown = {
      for (final show in _running.whereType<MomentShow>()) ...show.holds,
    };
    _held = {
      for (final place in _held)
        if (shown.contains(place)) place,
    };
  }

  void _hold(Set<TablePlace> places) {
    if (!mounted || places.isEmpty) return;
    // It has started and may be over.
    // ignore: invalid_use_of_protected_member
    setState(() => _held = {..._held, ...places});
  }

  _MomentStart? _showOf(
    TableMoment moment,
    Map<TablePlace, Rect> before,
    Rect? Function(PlayerSeat seat, TablePlace place) onBoard,
    Rect boards,
    ({Duration delay, bool waits}) Function(Set<TablePlace> cards) turnOf,
  ) {
    final TableMoment(:card, :hits, :seat, :from, :to) = moment;
    final state = widget.active.projectedState;
    final kind = moment.moment;
    final style = _look.momentStyle(kind);
    final isAtHome =
        card != null &&
        state.findInPlay(card.instanceId) != null &&
        !state.boardOf(seat).unplaced.contains(card.instanceId);
    final home = isAtHome ? _rectOf(.card(card.instanceId)) : null;
    if (isAtHome && home == null) return null;
    // A card in play has this size, whatever that in a hand or a pile is.
    final measure =
        home ??
        hits
            .map((hit) => onBoard(hit.seat, .card(hit.card.instanceId)))
            .nonNulls
            .firstOrNull ??
        _rectOf(.card(state.boardOf(seat).leader.instanceId));
    if (measure == null) return null;
    final usual = _Flight._widthIn(measure);
    final scale = usual / MomentPen.cardWidth;
    MomentPlace? placeOf(Rect? rect) => rect == null
        ? null
        : (at: rect.center / scale, width: _Flight._widthIn(rect) / scale);

    final shots = <MomentShot>[];
    final cards = <TablePlace>{};
    final holds = <TablePlace>{};
    int add(MomentShot shot) {
      shots.add(shot);
      return shots.length - 1;
    }

    Rect around(Offset middle, double width) => Rect.fromCenter(
      center: middle,
      width: width,
      height: BoardCardTile.heightFor(width),
    );
    int? shoot(
      CardInstance card,
      PlayerSeat seat,
      Rect at, {
      int? power,
      CardNumbers? old,
      bool isGone = false,
      bool inPlay = true,
    }) {
      final definition = widget.catalog[card.cardId];
      if (definition == null) return null;
      return add(
        MomentShot(
          at: at,
          isGone: isGone,
          tile: BoardCardTile(
            definition: definition,
            words: widget.catalog.words,
            instance: card,
            effectivePower: old?.power ?? power,
            effectiveCost: definition.cost == null || !inPlay
                ? null
                : old?.cost ?? state.effectiveCost(card, widget.catalog),
            grantedKeywords: inPlay
                ? old?.keywords ?? state.grantedKeywords(card, widget.catalog)
                : const {},
            width: at.width,
            inPlay: inPlay,
          ),
        ),
      );
    }

    final isEnergy = kind == .energy;
    // The pictures are there only later, so this remembers which is which.
    final targets =
        <
          ({int before, int? after, MomentHit hit, Offset at, MomentPlace? to})
        >[];
    for (final hit in hits) {
      final place = TablePlace.card(hit.card.instanceId);
      final after = hit.after;
      final rect = after == null
          ? onBoard(hit.seat, place)
          : _rectOf(place) ?? onBoard(hit.seat, place);
      final goesTo = switch (hit.goesTo) {
        final to? => placeOf(_rectOf(to)),
        null => null,
      };
      if (rect == null || after == null && goesTo == null) continue;
      final at = around(rect.center, _Flight._widthIn(rect));
      // The player has seen the new power while choosing how much Energy it is,
      // and the table shows it, too. The old one would only flicker in between.
      // Not so if an effect gives it.
      final old = _oldOf(hit.card.instanceId);
      final isNew = isEnergy && after != null && old == null;
      final first = shoot(
        isNew ? after : hit.card,
        hit.seat,
        at,
        power: isNew ? hit.powerAfter : hit.power,
        old: old,
        isGone: after == null,
      );
      if (first == null) continue;
      targets.add((
        before: first,
        after: after == null || isNew
            ? null
            : shoot(after, hit.seat, at, power: hit.powerAfter),
        hit: hit,
        at: rect.center / scale,
        to: goesTo,
      ));
      cards.add(place);
      if (after != null) holds.add(place);
    }
    // The table shows these without a target, too.
    if (targets.isEmpty && hits.isNotEmpty) return null;

    int? own;
    if (card != null && !isEnergy) {
      final place = TablePlace.card(card.instanceId);
      cards.add(place);
      if (home != null) {
        own = shoot(
          card,
          seat,
          around(home.center, usual),
          power: state.effectivePower(seat, card, widget.catalog),
          // What it gets itself comes with its own show.
          old: _oldOf(card.instanceId),
        );
        if (kind != .play) holds.add(place);
      } else {
        own = shoot(
          card,
          seat,
          around(boards.center, usual * 1.5),
          inPlay: false,
        );
      }
      if (own == null) return null;
    }
    final start = switch (from) {
      null => null,
      // It is still there. A card from the hand has the same place on the
      // table now.
      _ when kind == .block => placeOf(_rectOf(from)),
      _ => placeOf(before[from] ?? _rectOf(from)),
    };
    final end = to == null ? null : placeOf(_rectOf(to));
    final needsWay = kind == .event || kind == .counter;
    if (needsWay && (start == null || end == null)) return null;
    // Its name is said where it lies now, or where it was.
    final source = moment.by;
    final gone =
        kind == .effect &&
            card == null &&
            source != null &&
            start != null &&
            moment.word.isNotEmpty &&
            !hits.any((hit) => hit.card.instanceId == source.instanceId)
        ? shoot(source, seat, around(start.at * scale, usual), inPlay: false)
        : null;
    final energy = isEnergy
        ? [
            for (var i = 0; i < math.min(3, moment.energy); i++)
              add(
                MomentShot(
                  at: around(measure.center, usual),
                  tile: FittedBox(
                    child: EnergyCard(look: _look.energyGiving, width: usual),
                  ),
                ),
              ),
          ]
        : const <int>[];

    final isMine = seat == widget.active.bottomSeat;
    // Nobody in particular does it: then it is the Leader.
    final by = moment.by ?? card ?? state.boardOf(seat).leader;
    final power = switch (widget.catalog[by.cardId]) {
      final by? => powerOfCard(
        by,
        arrow: _look.arrowOf(isMine: isMine),
        powers: widget.catalog.manifest.powers,
      ),
      null => Power.fire,
    };
    MomentScene scene(List<CardDrawing> pictures) {
      final all = [
        for (final (:before, :after, :hit, :at, :to) in targets)
          MomentTarget(
            MomentCard(
              before: pictures[before],
              changed: after == null ? null : pictures[after],
              at: at,
              width: shots[before].at.width / scale,
            ),
            goesTo: to,
            isKnockedOut: hit.isKnockedOut,
            label: hit.label,
            isGood: hit.isGood,
          ),
      ];
      return MomentScene(
        moment: kind,
        style: style,
        knockOut: kind == .knockOut ? null : _look.momentStyle(.knockOut),
        boards: Rect.fromLTRB(
          boards.left / scale,
          boards.top / scale,
          boards.right / scale,
          boards.bottom / scale,
        ),
        card: isEnergy
            ? all.first.card
            : own == null
            ? null
            : MomentCard(
                before: pictures[own],
                at: (home ?? boards).center / scale,
              ),
        gone: gone == null ? null : pictures[gone],
        from: start,
        to: end,
        targets: isEnergy ? const [] : all,
        word: moment.word,
        energy: [for (final index in energy) pictures[index]],
        power: power,
        isMine: isMine,
      );
    }

    // How long it takes does not depend on the pictures.
    final plan = scene([for (final _ in shots) (_, _) {}]);
    final (:delay, :waits) = turnOf(cards);
    final key = UniqueKey();
    return _MomentStart(
      duration: plan.duration,
      cards: cards,
      leads: plan.leads,
      widget: MomentShow(
        key: key,
        shots: shots,
        scene: scene,
        scale: scale,
        delay: delay,
        waits: waits,
        holds: holds,
        arrivals: {
          if (kind == .play) ?to,
          for (final (:hit, after: _, before: _, at: _, to: _) in targets)
            if (hit.goesTo case final to? when _isInHand(to)) to,
        },
        shake: _shake,
        onReady: () {
          _hasBegun(key);
          _hold(holds);
        },
        onDone: _onDone,
      ),
    );
  }
}

/// A [MomentShow] before it is on the table.
class const _MomentStart({
  required final MomentShow widget,

  /// Every card that it shows.
  required final Set<TablePlace> cards,
  required final Duration leads,
  required final Duration duration,
});
