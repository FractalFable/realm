import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_tile.dart';
import '../ui/energy_card.dart';
import '../ui/moment_pen.dart';
import '../ui/moment_scene.dart';
import '../ui/moment_show.dart';
import '../ui/table_effects.dart' show TablePlace;
import '../ui/table_shake.dart';
import 'moment_look.dart';
import 'player_look.dart';
import 'player_looks.dart';
import 'power.dart';

/// Lets the player choose how each [CardMoment] looks, and shows it at once on
/// a small table.
class const MomentOptions({
  required final PlayerLooks looks,

  /// The cards on the small table are out of this.
  required final CardCatalog catalog,
  super.key,
}) extends StatefulWidget {
  @override
  State<MomentOptions> createState() => _MomentOptionsState();
}

class _MomentOptionsState extends State<MomentOptions> {
  /// For what the player chooses a style, or `null` for all at once.
  CardMoment? _moment;

  /// What the small table shows, or showed last.
  (CardMoment, MomentStyle)? _shown;
  int _times = 0;

  /// Each time another one, so that all of them can be seen.
  Power get _power => Power.values[_times % Power.values.length];

  void _choose(MomentStyle style) {
    widget.looks.look = widget.looks.look.withMoments(switch (_moment) {
      final moment? => [moment],
      null => CardMoment.values,
    }, style);
    _show(_moment ?? .play, style);
  }

  void _show(CardMoment moment, MomentStyle style) => setState(() {
    _shown = (moment, style);
    _times++;
  });

  void _pick(CardMoment? moment) {
    _moment = moment;
    final shown = moment ?? .play;
    _show(shown, widget.looks.look.momentStyle(shown));
  }

  String _nameOf(CardMoment moment) {
    final words = widget.catalog.words;
    return switch (moment) {
      .play => 'Playing a card',
      .effect => 'Using an effect',
      .event => 'Using an ${words.event}',
      .knockOut => words.knockedOut,
      .counter => 'Counter',
      .block => 'Block',
      .life => 'Losing ${words.life}',
      .energy => 'Giving ${words.energy}',
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.looks,
    builder: (context, _) {
      final look = widget.looks.look;
      final styles = {
        for (final moment in CardMoment.values) look.momentStyle(moment),
      };
      final chosen = switch (_moment) {
        final moment? => look.momentStyle(moment),
        null => styles.length == 1 ? styles.single : null,
      };
      final small = context.texts.body.copyWith(color: context.colors.inkSoft);
      return Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Text(
            'What you see when a card of either player does something. Each '
            'can look another way.',
            style: small,
          ),
          _SmallTable(
            catalog: widget.catalog,
            giving: look.energyGiving,
            shown: _shown,
            times: _times,
            power: _power,
            // Also what was chosen another time.
            onAgain: switch (_shown ?? (.play, look.momentStyle(.play))) {
              (_, .plain) => null,
              (final moment, final style) => () => _show(moment, style),
            },
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _Choice(
                id: 'corsair_moment_all',
                label: 'All at once',
                isChosen: _moment == null,
                onChosen: () => _pick(null),
              ),
              for (final moment in CardMoment.values)
                _Choice(
                  id: 'corsair_moment_${moment.name}',
                  label: switch (look.momentStyle(moment)) {
                    .plain => _nameOf(moment),
                    final style => '${_nameOf(moment)}: ${style.label}',
                  },
                  isChosen: _moment == moment,
                  onChosen: () => _pick(moment),
                ),
            ],
          ),
          Text(switch (_moment) {
            final moment? => _nameOf(moment),
            null => 'All at once',
          }, style: context.texts.label),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final style in MomentStyle.values)
                _Choice(
                  id: 'corsair_moment_style_${style.name}',
                  label: style.label,
                  isChosen: style == chosen,
                  onChosen: () => _choose(style),
                ),
            ],
          ),
          Text(switch (chosen) {
            .power =>
              'The power of the card does it. This is ${_power.label}: tap '
                  'the small table for the next one.',
            final style? => style.about,
            null => 'Not all look the same now.',
          }, style: small),
        ],
      );
    },
  );
}

class const _Choice({
  required final String id,
  required final String label,
  required final bool isChosen,
  required final VoidCallback onChosen,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    identifier: id,
    selected: isChosen,
    child: RealmChip(
      key: ValueKey(id),
      selected: isChosen,
      onSelected: (_) => onChosen(),
      child: Text(label),
    ),
  );
}

/// Two rows of cards on which a [MomentShow] can be seen.
class const _SmallTable({
  required final CardCatalog catalog,
  required final EnergyGiving giving,
  required final (CardMoment, MomentStyle)? shown,
  required final Power power,

  /// How often something was shown.
  required final int times,
  required final VoidCallback? onAgain,
}) extends StatefulWidget {
  @override
  State<_SmallTable> createState() => _SmallTableState();
}

/// The cards on the small table.
enum _Spot(final bool isMine, final double x) {
  leader(true, 0.36),
  character(true, 0.6),
  otherLeader(false, 0.36),
  otherCharacter(false, 0.6);

  TablePlace get place => .card('small_$name');
}

class _SmallTableState extends State<_SmallTable> {
  static const _height = 270.0;
  static const _cardWidth = 74.0;
  static const _scale = _cardWidth / MomentPen.cardWidth;

  final _shake = TableShake();
  Set<TablePlace> _held = const {};
  bool _isOver = true;

  late CardDefinition? _leader;
  late CardDefinition? _character;
  late CardDefinition? _otherCharacter;
  late CardDefinition? _event;

  @override
  void initState() {
    super.initState();
    _pick();
  }

  @override
  void didUpdateWidget(_SmallTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.catalog != oldWidget.catalog) _pick();
    if (widget.times == oldWidget.times) return;
    _held = const {};
    _isOver = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _pick() {
    CardDefinition? find(CardType type, {CardDefinition? not}) => widget
        .catalog
        .manifest
        .cards
        .where((card) => card.type == type && card != not)
        .firstOrNull;
    _leader = find(.leader);
    _character = find(.character);
    _otherCharacter = find(.character, not: _character) ?? _character;
    _event = find(.event) ?? _character;
  }

  CardDefinition? _cardOf(_Spot spot) => switch (spot) {
    .leader || .otherLeader => _leader,
    .character => _character,
    .otherCharacter => _otherCharacter,
  };

  Widget _tile(CardDefinition card, {int more = 0, bool inPlay = true}) =>
      BoardCardTile(
        definition: card,
        words: widget.catalog.words,
        effectivePower: inPlay ? (card.power ?? 0) + more : null,
        width: _cardWidth,
        inPlay: inPlay,
      );

  Offset _middle(_Spot spot, Size size) =>
      Offset(spot.x * size.width, (spot.isMine ? 0.74 : 0.26) * size.height);

  Rect _around(Offset middle) => Rect.fromCenter(
    center: middle,
    width: _cardWidth,
    height: BoardCardTile.heightFor(_cardWidth),
  );

  Widget? _show(Size size) {
    final (moment, style) = widget.shown!;
    final shots = <MomentShot>[];
    int add(Widget tile, Offset middle) {
      shots.add(MomentShot(tile: tile, at: _around(middle)));
      return shots.length - 1;
    }

    // What acts, what it does something to, and by how much that changes.
    final (_Spot? actor, _Spot? target, int more) = switch (moment) {
      .play || .energy => (.character, null, 0),
      .effect => (.character, .otherCharacter, -3000),
      .event => (null, .otherCharacter, -3000),
      .knockOut => (null, .otherCharacter, 0),
      .counter => (null, .leader, 2000),
      .block => (.character, null, 0),
      .life => (null, .otherLeader, 0),
    };
    final used = switch (moment) {
      .event => _event,
      .counter => _otherCharacter,
      _ => null,
    };
    if ([_leader, _character, _event].contains(null)) return null;
    final own = actor != null
        ? add(_tile(_cardOf(actor)!), _middle(actor, size))
        : used != null
        ? add(_tile(used, inPlay: false), size.center(.zero))
        : null;
    final hit = target == null
        ? null
        : add(_tile(_cardOf(target)!), _middle(target, size));
    final after = target == null || more == 0
        ? null
        : add(_tile(_cardOf(target)!, more: more), _middle(target, size));
    final given = moment == .energy
        ? add(
            FittedBox(
              child: EnergyCard(look: widget.giving, width: _cardWidth),
            ),
            size.center(.zero),
          )
        : null;
    MomentPlace at(double x, double y) => (
      at: Offset(x * size.width, y * size.height) / _scale,
      width: MomentPen.cardWidth * 0.8,
    );
    final place = switch (moment) {
      .play || .effect || .energy || .block => _Spot.character.place,
      _ => null,
    };

    return MomentShow(
      key: ValueKey(widget.times),
      shots: shots,
      scale: _scale,
      delay: .zero,
      holds: {
        if (moment != .play) ?place,
        if (moment != .knockOut) ?target?.place,
      },
      arrivals: {if (moment == .play) ?place},
      shake: _shake,
      scene: (pictures) => MomentScene(
        moment: moment,
        style: style,
        boards: Offset.zero & size / _scale,
        card: own == null
            ? null
            : MomentCard(
                before: pictures[own],
                at:
                    (actor == null
                        ? size.center(.zero)
                        : _middle(actor, size)) /
                    _scale,
              ),
        power: widget.power,
        from: switch (moment) {
          .play || .event || .counter => at(0.5, 1.25),
          .energy => at(0.08, 0.8),
          .block => (
            at: _middle(.leader, size) / _scale,
            width: MomentPen.cardWidth,
          ),
          .knockOut || .life => (
            at: _middle(.character, size) / _scale,
            width: MomentPen.cardWidth,
          ),
          _ => null,
        },
        to: used == null ? null : at(0.9, 0.74),
        targets: [
          if (hit != null)
            MomentTarget(
              MomentCard(
                before: pictures[hit],
                changed: after == null ? null : pictures[after],
                at: _middle(target!, size) / _scale,
              ),
              goesTo: moment == .knockOut ? at(0.9, 0.26) : null,
              isKnockedOut: moment == .knockOut,
              label: more == 0 ? null : (more < 0 ? '−${-more}' : '+$more'),
              isGood: more > 0,
            ),
        ],
        word: switch (moment) {
          .effect => 'MAIN!',
          .event => '${widget.catalog.words.event.toUpperCase()}!',
          .energy => '+1000!',
          _ => '',
        },
        energy: [if (given != null) pictures[given]],
      ),
      onReady: () => setState(() {
        _held = {if (moment != .play) ?place, ?target?.place};
      }),
      onDone: (_) => setState(() {
        _held = const {};
        _isOver = true;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final corners = BorderRadius.circular(10);
    final shown = widget.shown;
    final isPlain = shown == null || shown.$2 == .plain;
    return Semantics(
      identifier: 'corsair_moment_again',
      label: 'Show again',
      button: widget.onAgain != null,
      excludeSemantics: true,
      onTap: widget.onAgain,
      child: GestureDetector(
        key: const ValueKey('corsair_moment_again'),
        behavior: .opaque,
        onTap: widget.onAgain,
        child: Container(
          height: _height,
          decoration: BoxDecoration(
            color: colors.sunken,
            borderRadius: corners,
            border: Border.all(color: colors.lineStrong),
          ),
          child: ClipRRect(
            borderRadius: corners,
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.biggest;
                // A card that is played is not there before.
                final isComing = !_isOver && shown?.$1 == .play && !isPlain;
                return Stack(
                  fit: .expand,
                  children: [
                    ShakenTable(
                      shake: _shake,
                      child: Stack(
                        children: [
                          for (final spot in _Spot.values)
                            if (_cardOf(spot) case final card?)
                              Positioned.fromRect(
                                rect: _around(_middle(spot, size)),
                                child: Opacity(
                                  opacity:
                                      _held.contains(spot.place) ||
                                          isComing && spot == .character
                                      ? 0
                                      : 1,
                                  child: _tile(card),
                                ),
                              ),
                        ],
                      ),
                    ),
                    if (!_isOver && !isPlain) ?_show(size),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
