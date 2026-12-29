import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'place_painting.dart';
import 'sea_painting.dart';

/// The time of day in the picture of an encounter. It is a picture, so it does
/// not follow the brand, but in the dark theme the sun is down.
enum EncounterSky {
  /// Early in a sea.
  morning(
    high: Color(0xFF6FB7DE),
    low: Color(0xFFFFE3C2),
    far: Color(0xFF6CC3D5),
    near: Color(0xFF1F7FA6),
    orb: Color(0xFFFFF6D6),
    light: Color(0xFFFFF7EC),
    orbAt: Offset(0.3, 0.32),
    hasStars: false,
  ),

  /// Halfway.
  noon(
    high: Color(0xFF2F8FD0),
    low: Color(0xFFBFE8F5),
    far: Color(0xFF52BFD8),
    near: Color(0xFF156A9E),
    orb: Color(0xFFFFFBE0),
    light: Color(0xFFFFFFFF),
    orbAt: Offset(0.42, 0.17),
    hasStars: false,
  ),

  /// Close to the boss.
  sunset(
    high: Color(0xFF5B5FA8),
    low: Color(0xFFFFB071),
    far: Color(0xFFE59A7E),
    near: Color(0xFF2E5C8C),
    orb: Color(0xFFFFE2A0),
    light: Color(0xFFFFDCC0),
    orbAt: Offset(0.36, 0.42),
    hasStars: false,
  ),

  /// Early in a sea, in the dark theme.
  dusk(
    high: Color(0xFF1D2350),
    low: Color(0xFFB0596A),
    far: Color(0xFF6B4A70),
    near: Color(0xFF13274A),
    orb: Color(0xFFFFC48A),
    light: Color(0xFFC9A9BE),
    orbAt: Offset(0.36, 0.44),
    hasStars: true,
  ),

  /// Halfway, in the dark theme.
  night(
    high: Color(0xFF08132B),
    low: Color(0xFF2B5078),
    far: Color(0xFF2A5475),
    near: Color(0xFF081C33),
    orb: Color(0xFFF3F1DC),
    light: Color(0xFFA9BBDD),
    orbAt: Offset(0.4, 0.2),
    hasStars: true,
  ),

  /// Close to the boss, in the dark theme.
  witching(
    high: Color(0xFF0A1226),
    low: Color(0xFF1F6A62),
    far: Color(0xFF1E5A5C),
    near: Color(0xFF08202B),
    orb: Color(0xFFE2F5DC),
    light: Color(0xFF9FC7BE),
    orbAt: Offset(0.3, 0.26),
    hasStars: true,
  );

  const EncounterSky({
    required this.high,
    required this.low,
    required this.far,
    required this.near,
    required this.orb,
    required this.light,
    required this.orbAt,
    required this.hasStars,
  });

  /// The later in a sea, the later in the day.
  factory EncounterSky.of(Brightness brightness, int row) {
    final part = (row * 3 ~/ VoyageMap.length).clamp(0, 2);
    return brightness == .dark
        ? const [dusk, night, witching][part]
        : const [morning, noon, sunset][part];
  }

  /// The sky at the top, and at the horizon.
  final Color high;
  final Color low;

  /// The water at the horizon, and in front.
  final Color far;
  final Color near;

  /// The sun or the moon.
  final Color orb;

  /// Laid over islands and ships.
  final Color light;

  /// Where the sun or the moon is, as a part of the picture.
  final Offset orbAt;
  final bool hasStars;
}

/// The island where the player is, seen from the water, as their ship gets
/// there. The two are inside of it, so nothing should cover it. The sky and the
/// water go on around it.
class EncounterScene extends StatefulWidget {
  /// Creates an [EncounterScene].
  const EncounterScene({
    required this.run,
    required this.place,
    required this.around,
    super.key,
    this.picture,
    this.arrives = true,
  });

  /// Where the player is.
  final VoyageRun run;

  /// What is there.
  final VoyagePlace place;

  /// How far the sky and the water go, from the top left corner of this. What
  /// happens at the island lies on them.
  final Size around;

  /// How the island looks, if somebody has drawn it.
  final PlacePicture? picture;

  /// Whether the ship is only just coming, or already there.
  final bool arrives;

  @override
  State<EncounterScene> createState() => _EncounterSceneState();
}

class _EncounterSceneState extends State<EncounterScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _arrival = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool _hasStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasStarted) {
      return;
    }
    _hasStarted = true;
    if (widget.arrives && !MediaQuery.disableAnimationsOf(context)) {
      _arrival.forward();
    } else {
      _arrival.value = 1;
    }
  }

  @override
  void dispose() {
    _arrival.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final EncounterScene(:run, :place, :around, :picture) = widget;
    final sky = EncounterSky.of(
      RealmStyle.of(context).brightness,
      math.max(run.row, 0),
    );
    final seed = islandSeed(run, run.row, run.column ?? 0);
    return ExcludeSemantics(
      child: SizedBox.expand(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final Size(:width, :height) = constraints.biggest;
            // Flags and trees reach up to its edge.
            final island = math.min(height, width * 0.58);
            final ship = math.min(height * 0.32, width * 0.24);
            // Its shore begins a little below the horizon.
            final top = height * 0.57 - island * 0.51;
            return Stack(
              clipBehavior: .none,
              children: [
                Positioned(
                  left: 0,
                  top: 0,
                  width: around.width,
                  height: around.height,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      isComplex: true,
                      painter: _SkyPainter(
                        sky: sky,
                        seed: seed,
                        scene: constraints.biggest,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: width * 0.7 - island / 2,
                  top: top,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: .square(island),
                      painter: IslandPainter(
                        place: place,
                        seed: seed,
                        light: sky.light,
                        isClose: true,
                        picture: picture,
                      ),
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: _arrival,
                  child: CustomPaint(
                    size: .square(ship),
                    painter: ShipPainter(light: sky.light),
                  ),
                  builder: (context, child) {
                    final part = Curves.easeOutCubic.transform(_arrival.value);
                    // It rocks less and less as it slows down.
                    final rock =
                        math.sin(_arrival.value * math.pi * 5) * (1 - part);
                    return Positioned(
                      left: ui.lerpDouble(-ship, width * 0.2, part),
                      top: height * 0.72 - ship * 0.8 + rock * ship * 0.05,
                      child: Transform.rotate(angle: rock * 0.09, child: child),
                    );
                  },
                ),
                if (picture != null)
                  Positioned(
                    left: 0,
                    top: 0,
                    width: around.width,
                    height: around.height,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: AirPainter(air: picture.air, seed: seed),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Paints the sky, the horizon, and the water.
class _SkyPainter extends CustomPainter {
  const _SkyPainter({
    required this.sky,
    required this.seed,
    required this.scene,
  });

  final EncounterSky sky;
  final int seed;

  /// Where the island and the ship are, from the top left corner. The sky and
  /// the water also fill what is around it.
  final Size scene;

  static const double _horizon = 0.54;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final width = size.width;
    final height = scene.height;
    final horizon = height * _horizon;
    final air = Rect.fromLTRB(0, 0, width, horizon);
    final water = Rect.fromLTRB(0, horizon, width, size.height);
    canvas.drawRect(
      air,
      Paint()
        ..shader = ui.Gradient.linear(air.topCenter, air.bottomCenter, [
          sky.high,
          sky.low,
        ]),
    );
    if (sky.hasStars) {
      // With their own chance, so that the clouds stay where they are when the
      // sky gets taller.
      final random = math.Random(seed + 1);
      for (var i = 0; i < width * horizon / 2600; i++) {
        final y = random.nextDouble() * horizon * 0.85;
        canvas.drawCircle(
          Offset(random.nextDouble() * width, y),
          0.5 + random.nextDouble() * 1.1,
          Paint()
            ..color = const Color(0xFFFFFFFF)
                .withValues(alpha: 0.85 - 0.75 * y / horizon),
        );
      }
    }
    final orb = Offset(scene.width * sky.orbAt.dx, height * sky.orbAt.dy);
    final radius = height * 0.075;
    canvas
      ..drawCircle(
        orb,
        radius * 5,
        Paint()
          ..shader = ui.Gradient.radial(orb, radius * 5, [
            sky.orb.withValues(alpha: 0.55),
            sky.orb.withValues(alpha: 0),
          ]),
      )
      ..drawCircle(orb, radius, Paint()..color = sky.orb);
    final clouds = (width / 300).round().clamp(2, 4);
    for (var i = 0; i < clouds; i++) {
      _paintCloud(
        canvas,
        Offset(
          width * (i + 0.2 + random.nextDouble() * 0.6) / clouds,
          horizon * (0.26 + random.nextDouble() * 0.4),
        ),
        height * (0.09 + random.nextDouble() * 0.07),
      );
    }
    _paintFarIslands(canvas, random, width, horizon, height);
    canvas.drawRect(
      water,
      Paint()
        ..shader = ui.Gradient.linear(water.topCenter, water.bottomCenter, [
          sky.far,
          sky.near,
        ]),
    );
    _paintGlitter(canvas, random, orb.dx, water, radius);
    _paintWaves(canvas, random, water);
  }

  void _paintCloud(Canvas canvas, Offset at, double size) {
    final paint = Paint()
      // By night they hide the stars behind them.
      ..color = sky.hasStars
          ? Color.lerp(sky.high, sky.low, 0.55)!
          : Color.lerp(
              sky.low,
              const Color(0xFFFFFFFF),
              0.6,
            )!.withValues(alpha: 0.8);
    final cloud = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: at, width: size * 3.4, height: size * 0.5),
          .circular(size * 0.25),
        ),
      );
    for (final (dx, dy, r) in const [
      (-0.75, -0.18, 0.42),
      (-0.05, -0.38, 0.6),
      (0.7, -0.16, 0.4),
    ]) {
      cloud.addOval(
        Rect.fromCircle(center: at + Offset(dx, dy) * size, radius: r * size),
      );
    }
    // Flat at the bottom, and one shape, so that nothing overlaps visibly.
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(
          at.dx - size * 2,
          at.dy - size * 2,
          at.dx + size * 2,
          at.dy + size * 0.25,
        ),
      )
      ..drawPath(cloud, paint)
      ..restore();
  }

  void _paintFarIslands(
    Canvas canvas,
    math.Random random,
    double width,
    double horizon,
    double height,
  ) {
    final paint = Paint()..color = Color.lerp(sky.low, sky.near, 0.45)!;
    for (final x in [0.06, 0.52, 0.95]) {
      final center = width * (x + (random.nextDouble() - 0.5) * 0.08);
      final half = height * (0.16 + random.nextDouble() * 0.16);
      final top = height * (0.04 + random.nextDouble() * 0.06);
      canvas.drawPath(
        Path()
          ..moveTo(center - half, horizon)
          ..quadraticBezierTo(
            center - half * 0.4,
            horizon - top * 0.4,
            center - half * 0.15,
            horizon - top,
          )
          ..quadraticBezierTo(
            center + half * 0.2,
            horizon - top * 1.1,
            center + half * 0.4,
            horizon - top * 0.45,
          )
          ..lineTo(center + half, horizon)
          ..close(),
        paint,
      );
    }
  }

  /// The way of light below the sun or the moon.
  void _paintGlitter(
    Canvas canvas,
    math.Random random,
    double x,
    Rect water,
    double radius,
  ) {
    const lines = 16;
    for (var i = 0; i < lines; i++) {
      final part = i / lines;
      final half = radius * (0.5 + part * 1.5) * (0.5 + random.nextDouble());
      final middle = x + (random.nextDouble() - 0.5) * radius * (0.4 + part);
      final y = water.top + 3 + water.height * part;
      canvas.drawLine(
        Offset(middle - half, y),
        Offset(middle + half, y),
        Paint()
          ..color = sky.orb.withValues(alpha: 0.6 * (1 - part))
          ..strokeWidth = 1.5 + part * 2
          ..strokeCap = .round,
      );
    }
  }

  /// Small and close together far away, larger in front.
  void _paintWaves(Canvas canvas, math.Random random, Rect water) {
    for (var i = 0; i < water.width * water.height / 1700; i++) {
      final part = math.pow(random.nextDouble(), 1.4).toDouble();
      final x = random.nextDouble() * water.width;
      final y = water.top + 4 + part * (water.height - 4);
      final w = 4 + part * 13;
      canvas.drawPath(
        Path()
          ..moveTo(x - w, y)
          ..quadraticBezierTo(x - w / 2, y - w * 0.4, x, y)
          ..quadraticBezierTo(x + w / 2, y - w * 0.4, x + w, y),
        Paint()
          ..color = const Color(0xFFFFFFFF)
              .withValues(alpha: sky.hasStars ? 0.16 : 0.32)
          ..style = .stroke
          ..strokeWidth = 1 + part
          ..strokeCap = .round,
      );
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.sky != sky || old.seed != seed || old.scene != scene;
}
