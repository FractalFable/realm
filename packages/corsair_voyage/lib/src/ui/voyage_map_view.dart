import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'sea_painting.dart';
import 'voyage_texts.dart';

/// The map of a sea: islands, the ways between them, and the ship of the player,
/// which sails to the island that they choose. It goes from the left to the
/// right, or down where there is no room for that.
class VoyageMapView extends StatefulWidget {
  /// Creates a [VoyageMapView].
  const VoyageMapView({
    required this.map,
    required this.run,
    required this.sea,
    required this.islands,
    required this.pictures,
    required this.room,
    required this.onSail,
    super.key,
  });

  /// The places and the ways between them.
  final VoyageMap map;

  /// Where the player is.
  final VoyageRun run;

  /// The names of the sea.
  final VoyageSea sea;

  /// The names of the islands, by row and column.
  final List<List<String>> islands;

  /// How islands look, by name.
  final Map<String, PlacePicture> pictures;

  /// How high the part of the window is that the words and the map can fill.
  final double room;

  /// Goes to a place in the next row.
  final void Function(int column) onSail;

  @override
  State<VoyageMapView> createState() => _VoyageMapViewState();
}

class _VoyageMapViewState extends State<VoyageMapView>
    with TickerProviderStateMixin {
  final _next = GlobalKey();
  late final AnimationController _sailing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  /// Shows where the ship is and where it can go, for a moment only, so that a
  /// map on which nobody does anything costs nothing.
  late final AnimationController _rings = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6400),
  );

  /// The place in the next row that the ship is on its way to.
  int? _target;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_next.currentContext case final context?) {
        Scrollable.ensureVisible(context, alignment: 0.4);
      }
      _startRings();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also if the player turns motion off while they run.
    if (MediaQuery.disableAnimationsOf(context)) {
      _rings.value = 0;
    }
  }

  void _startRings() {
    if (mounted && !MediaQuery.disableAnimationsOf(context)) {
      _rings.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(VoyageMapView old) {
    super.didUpdateWidget(old);
    // The journey is over, or another tab went somewhere else.
    if (old.run.row != widget.run.row || old.run.sea != widget.run.sea) {
      _target = null;
      _sailing.reset();
      _startRings();
    }
  }

  @override
  void dispose() {
    _rings.dispose();
    _sailing.dispose();
    super.dispose();
  }

  Future<void> _sailTo(int column) async {
    if (_target != null) {
      return;
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      setState(() => _target = column);
      await _sailing.forward(from: 0);
      if (!mounted) {
        return;
      }
    }
    widget.onSail(column);
    // It stays here if the player could not go there after all.
    if (mounted) {
      setState(() => _target = null);
      _sailing.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    final VoyageMapView(:map, :run, :sea, :room) = widget;
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final title = Semantics(
      header: true,
      child: Text('Sea ${run.sea}: ${sea.name}', style: context.texts.title),
    );
    final hint = Text(
      run.row < 0
          ? 'Choose the island to sail to first. The boss waits on the last '
                'one.'
          : 'Choose the island to sail to next. The golden lines show where '
                'your ship can go.',
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < _SeaChart.wideFrom) {
          return Column(
            crossAxisAlignment: .stretch,
            spacing: 12,
            children: [
              title,
              hint,
              _sea(
                context,
                _SeaChart.down(
                  map: map,
                  run: run,
                  width: width,
                  textScale: textScale,
                ),
              ),
            ],
          );
        }
        return SizedBox(
          // All of the window, but never so low that the islands get small, or
          // so high that they are far apart.
          height: math.max(
            math.min(room, width * 0.75),
            _SeaChart.lowest(textScale) +
                (textScale < 1.2 ? 48 : 90 * textScale),
          ),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 8,
            children: [
              // In one line, so that the map gets the height.
              Wrap(
                spacing: 20,
                crossAxisAlignment: .center,
                children: [title, hint],
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => _sea(
                    context,
                    _SeaChart.across(
                      map: map,
                      run: run,
                      size: constraints.biggest,
                      textScale: textScale,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sea(BuildContext context, _SeaChart chart) {
    final VoyageMapView(:map, :run, :islands) = widget;
    final colors = SeaColors.of(RealmStyle.of(context).brightness);
    final nextRow = run.row + 1;
    final open = nextRow < VoyageMap.length
        ? map.nextFrom(nextRow, run.column)
        : const <int>[];
    final target = _target;
    final route = target == null
        ? null
        : chart.route(nextRow, run.column, target);
    final ship = CustomPaint(
      size: .square(chart.shipSize),
      painter: ShipPainter(light: colors.light),
    );
    return SizedBox.fromSize(
      size: chart.size,
      child: Stack(
        clipBehavior: .none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                isComplex: true,
                painter: SeaPainter(
                  colors: colors,
                  seed: run.seed + run.sea,
                  clearance: chart.islandSize * 0.5,
                  rose: chart.rose,
                  roseSize: 34 * chart.scale,
                  routes: [
                    for (final (:row, :from, :to) in chart.links)
                      (
                        chart.route(row, from, to),
                        row == nextRow && from == run.column
                            ? .open
                            : chart.wasSailed(row, from, to)
                            ? .sailed
                            : .far,
                      ),
                  ],
                ),
              ),
            ),
          ),
          // No light goes beyond the sea.
          Positioned.fill(
            child: ClipRRect(
              borderRadius: SeaPainter.corners,
              child: IgnorePointer(
                child: Stack(
                  children: [
                    for (final (row, column) in [
                      (run.row, run.column),
                      for (final column in open) (nextRow, column),
                    ])
                      Positioned.fromRect(
                        rect: chart.glow(row, column),
                        child: RepaintBoundary(
                          child: CustomPaint(
                            key: ValueKey('corsair_voyage_glow_${row}_$column'),
                            painter: GlowPainter(
                              color: row == run.row
                                  ? colors.hereGlow
                                  : colors.openGlow,
                              isHere: row == run.row,
                              rings: _rings,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          for (final (row, places) in map.rows.indexed)
            for (final (column, place) in places.indexed)
              Positioned.fromRect(
                rect: chart.slot(row, column),
                // The ship next to it moves in every frame.
                child: RepaintBoundary(
                  child: _Island(
                    key: row == nextRow && column == open.firstOrNull
                        ? _next
                        : null,
                    name: 'corsair_voyage_place_${row}_$column',
                    title: islands[row][column],
                    place: place,
                    picture: widget.pictures[islands[row][column]],
                    size: chart.islandSize,
                    textScale: chart.nameScale,
                    width: chart.slot(row, column).width,
                    seed: islandSeed(run, row, column),
                    colors: colors,
                    isHere: row == run.row && column == run.column,
                    isPast:
                        row < run.row || row == run.row && column != run.column,
                    onPressed: row == nextRow && open.contains(column)
                        ? () => unawaited(_sailTo(column))
                        : null,
                  ),
                ),
              ),
          AnimatedBuilder(
            animation: _sailing,
            child: ship,
            builder: (context, ship) {
              final (at, isWestward) = chart.shipAt(
                route,
                Curves.easeInOut.transform(_sailing.value),
              );
              return Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: at,
                  width: chart.shipSize,
                  height: chart.shipSize,
                ),
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Transform.flip(flipX: isWestward, child: ship),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Where everything is on the map of a sea.
class _SeaChart {
  /// From the left to the right, as large as [size] allows.
  _SeaChart.across({
    required this.map,
    required this.run,
    required this.size,
    required double textScale,
  }) : isWide = true {
    scale = math.min(
      size.height / lowest(textScale),
      // From here on, there is water between neighbors.
      math.max(1, size.width / 1210),
    );
    islandSize = _island * scale;
    _labelHeight = _wideLabel(textScale) * nameScale;
    _step = (size.width - _start * scale) / map.rows.length;
  }

  /// Down, for a narrow window. The page scrolls.
  _SeaChart.down({
    required this.map,
    required this.run,
    required double width,
    required double textScale,
  }) : isWide = false {
    islandSize = (width / 4.2).clamp(88, 132);
    scale = islandSize / 88;
    _labelHeight = 60 * textScale * nameScale;
    _step = islandSize + 26 + _labelHeight;
    // The name of the last island ends below its step when text is large.
    size = Size(
      width,
      80 * scale + _step * map.rows.length + 0.36 * _labelHeight,
    );
  }

  /// How wide a map that goes from the left to the right is at least.
  static const double wideFrom = 960;

  /// Of an island on such a map, and of the water before the first one, where
  /// [scale] is 1.
  static const double _island = 112;
  static const double _start = 90;

  /// Long names need a second line where there is little room for one.
  static double _wideLabel(double textScale) =>
      (textScale < 1.2 ? 44 : 60) * textScale;

  /// The height in which three islands with their names fit above each other.
  static double lowest(double textScale) =>
      3 * (_island + _wideLabel(textScale)) + 42;

  final VoyageMap map;
  final VoyageRun run;

  /// Whether the way leads from the left to the right.
  final bool isWide;
  late final Size size;
  late final double islandSize;

  /// How much larger everything is than on a small map.
  late final double scale;

  /// Names grow less than islands, because they are readable already.
  double get nameScale => math.max(1, 1 + (scale - 1) / 2);

  /// From one row to the next.
  late final double _step;

  double get shipSize => islandSize * 0.6;

  /// Name and kind are below the island.
  late final double _labelHeight;

  /// In a corner without islands: the start of a sea is always in the middle.
  Offset get rose => const Offset(1, 1) * ((isWide ? 56 : 50) * scale);

  /// The middle of an island. Without a [column], it is the start of the sea.
  Offset at(int row, int? column) {
    if (column == null) {
      return isWide
          ? Offset(46 * scale, size.height / 2)
          : Offset(size.width / 2, 48 * scale);
    }
    final random = math.Random(run.seed + run.sea * 1000 + row * 10 + column);
    final alone = map.rows[row].length == 1;
    // A little off the grid, so that it looks like a sea and not like a table.
    final along = (random.nextDouble() - 0.5) * (isWide ? 22 : 26) * scale;
    final across =
        (random.nextDouble() - 0.5) *
        (alone
            ? 90
            : isWide
            // Three above each other have less room to move.
            ? (map.rows[row].length > 2 ? 20 : 34)
            : 8) *
        scale;
    final place = map.positionOf(row, column);
    return isWide
        ? Offset(
            _start * scale + _step * (row + 0.46) + along,
            // Neither the island nor its name sticks out of the map.
            (size.height * place + across - _labelHeight / 2).clamp(
              islandSize / 2 + 4,
              size.height - islandSize / 2 - _labelHeight - 4,
            ),
          )
        : Offset(
            size.width * place + across,
            96 * scale + _step * (row + 0.36) + along,
          );
  }

  /// Where the light around an island is, or around the ship at the start of
  /// the sea, which is close to the edge.
  Rect glow(int row, int? column) => column == null
      ? Rect.fromCenter(
          center: at(row, column),
          width: islandSize,
          height: islandSize,
        )
      : Rect.fromCenter(
          // The land is below the middle of the picture.
          center: at(row, column) + Offset(0, islandSize * 0.17),
          width: islandSize * 1.7,
          height: islandSize * 1.7,
        );

  /// The room for an island and its name.
  Rect slot(int row, int column) {
    final center = at(row, column);
    final width = isWide
        ? _step - 6
        : size.width / map.rows[row].length.clamp(2, 3) - 6;
    return Rect.fromLTWH(
      center.dx - width / 2,
      center.dy - islandSize / 2,
      width,
      islandSize + _labelHeight,
    );
  }

  /// All ways, to a `row` from the one before.
  Iterable<({int row, int? from, int to})> get links sync* {
    for (final (row, places) in map.rows.indexed) {
      for (var to = 0; to < places.length; to++) {
        if (row == 0) {
          yield (row: 0, from: null, to: to);
          continue;
        }
        for (var from = 0; from < map.rows[row - 1].length; from++) {
          if (map.isLinked(row, from, to)) {
            yield (row: row, from: from, to: to);
          }
        }
      }
    }
  }

  bool wasSailed(int row, int? from, int to) =>
      row < run.path.length &&
      run.path[row] == to &&
      (row == 0 || run.path[row - 1] == from);

  Path route(int row, int? from, int to) =>
      seaRoute(at(row - 1, from), at(row, to), bendsLeft: (row + to).isEven);

  /// The ship does not stick out of the map.
  Offset _onMap(Offset ship) =>
      Offset(math.max(shipSize / 2 + 4, ship.dx), ship.dy);

  /// Where the ship is after a `part` of `route`, and whether it sails to the
  /// left. In front of an island, it lies at its shore.
  (Offset, bool) shipAt(Path? route, double part) {
    final berth = Offset(-islandSize * 0.42, islandSize * 0.3);
    final column = run.column;
    if (route == null) {
      return (
        _onMap(at(run.row, column) + (column == null ? .zero : berth)),
        false,
      );
    }
    final metric = route.computeMetrics().single;
    final tangent = metric.getTangentForOffset(metric.length * part)!;
    // From one berth to the other.
    final off = column == null ? berth * part : berth;
    return (_onMap(tangent.position + off), tangent.vector.dx < -0.2);
  }
}

class _Island extends StatelessWidget {
  const _Island({
    required this.name,
    required this.title,
    required this.place,
    required this.picture,
    required this.size,
    required this.textScale,
    required this.width,
    required this.seed,
    required this.colors,
    required this.isHere,
    required this.isPast,
    required this.onPressed,
    super.key,
  });

  /// For tests.
  final String name;

  /// What the island is called.
  final String title;
  final VoyagePlace place;
  final PlacePicture? picture;
  final double size;

  /// How much larger the names are than small text.
  final double textScale;

  /// How wide the names can be.
  final double width;
  final int seed;
  final SeaColors colors;
  final bool isHere;
  final bool isPast;

  /// `null` if the player cannot go here now.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final app = context.colors;
    final (:label, :icon) = placeText(place);
    final isOpen = onPressed != null;
    final glow = isHere
        ? colors.hereGlow
        : isOpen
        ? colors.openGlow
        : null;
    final (background, foreground) = switch (place) {
      _ when glow != null => (glow, SeaColors.ink),
      .boss when !isPast => (app.dangerSoft, app.onDangerSoft),
      .elite when !isPast => (app.emberSoft, app.onEmberSoft),
      _ => (app.surface, app.ink),
    };
    final texts = context.texts;
    final titleStyle = texts.small.copyWith(
      fontSize: texts.small.fontSize! * textScale,
      color: foreground,
      fontWeight: .w700,
      height: 1.15,
    );
    final labelStyle = texts.tiny.copyWith(
      fontSize: texts.tiny.fontSize! * textScale,
      color: foreground,
    );
    final kind = isHere ? 'You are here' : label;
    final iconSize = 13 * textScale;
    // Names break between words only. A word that is too long for its place
    // makes the whole label a little smaller.
    final labelWidth = [
      width,
      _longestWord(context, title, titleStyle) + 16,
      _longestWord(context, kind, labelStyle) + 16 + iconSize + 4,
    ].reduce(math.max);
    final content = Column(
      children: [
        CustomPaint(
          size: .square(size),
          painter: IslandPainter(
            place: place,
            seed: seed,
            light: colors.light,
            glow: glow,
            isFaded: isPast,
            picture: picture,
          ),
        ),
        // The names stay in their place, however large the letters are.
        Expanded(
          child: FittedBox(
            fit: .scaleDown,
            alignment: .topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: labelWidth),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const .symmetric(horizontal: 8, vertical: 3),
                  child: Column(
                    mainAxisSize: .min,
                    children: [
                      Text(title, textAlign: .center, style: titleStyle),
                      Row(
                        mainAxisSize: .min,
                        spacing: 4,
                        children: [
                          Icon(icon, size: iconSize, color: foreground),
                          Flexible(child: Text(kind, style: labelStyle)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    return Semantics(
      identifier: name,
      container: true,
      explicitChildNodes: !isOpen,
      child: isOpen
          ? RealmPressable(
              key: ValueKey(name),
              onPressed: onPressed,
              corners: BorderRadius.circular(16),
              child: content,
            )
          : KeyedSubtree(key: ValueKey(name), child: content),
    );
  }

  static double _longestWord(
    BuildContext context,
    String text,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: .ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.minIntrinsicWidth.ceilToDouble();
    painter.dispose();
    return width;
  }
}
