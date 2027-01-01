import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/player_look.dart';
import '../look/player_looks.dart';
import 'ink_mats.dart';

/// Fills its room with [design], as a [kind].
class const DesignPaint({
  required final LookDesign design,
  required final LookKind kind,

  /// Instead of an own picture that is damaged.
  final Widget fallback = const SizedBox.shrink(),
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    Widget show(ImageProvider image, PictureCrop crop) => LoadedPicture(
      image: image,
      fallback: fallback,
      builder: (picture) => RepaintBoundary(
        child: CustomPaint(painter: _PicturePainter(picture, crop)),
      ),
    );
    switch (design) {
      case DrawnDesign(:final pattern, :final color):
        final paint = CustomPaint(
          painter: _DesignPainter(pattern, color, kind),
        );
        // A browser draws the whole table again for each frame of what moves.
        return RepaintBoundary(
          child: pattern.isInk && kind == .mat
              ? StillPicture(
                  look: design,
                  child: SizedBox.expand(child: paint),
                )
              : paint,
        );
      case OwnPicture(:final id):
        final looks = LookScope.maybeOf(context);
        final image = looks?.imageOf(id);
        if (looks == null || image == null) return fallback;
        return show(image, looks.cropOf(id));
      case SharedPicture(:final file, :final crop):
        return show(MemoryImage(file), crop);
    }
  }
}

/// Builds with [image] once it is there.
class const LoadedPicture({
  required final ImageProvider image,
  required final Widget Function(ui.Image picture) builder,

  /// Instead of a picture that is damaged.
  required final Widget fallback,
  super.key,
}) extends StatefulWidget {
  @override
  State<LoadedPicture> createState() => _LoadedPictureState();
}

class _LoadedPictureState extends State<LoadedPicture> {
  late final _listener = ImageStreamListener(
    (info, _) => setState(() {
      _info?.dispose();
      _info = info;
      _isDamaged = false;
    }),
    onError: (_, _) => setState(() => _isDamaged = true),
  );
  ImageStream? _stream;
  ImageInfo? _info;
  bool _isDamaged = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(LoadedPicture old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _load();
  }

  void _load() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_info) {
    _ when _isDamaged => widget.fallback,
    final info? => widget.builder(info.image),
    null => const SizedBox.shrink(),
  };
}

class const _PicturePainter(final ui.Image picture, final PictureCrop crop)
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final whole = Size(picture.width.toDouble(), picture.height.toDouble());
    canvas.drawImageRect(
      picture,
      crop.partOf(whole, size),
      Offset.zero & size,
      Paint()..filterQuality = .medium,
    );
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      old.picture != picture || old.crop != crop;
}

class const _DesignPainter(
  final LookPattern pattern,
  final LookColor color,
  final LookKind kind,
) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final area = Offset.zero & size;
    final LookColor(:base, :accent) = color;
    final deep = Color.lerp(base, const Color(0xFF000000), 0.38)!;
    canvas
      ..save()
      ..clipRect(area)
      ..drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: .topLeft,
            end: .bottomRight,
            colors: [base, deep],
          ).createShader(area),
      );
    final isSleeve = kind == .sleeve;
    // How large the parts of a pattern are.
    final unit = isSleeve ? size.width / 4 : size.shortestSide / 5;
    final line = Paint()
      ..style = .stroke
      ..strokeWidth = math.max(0.5, unit * 0.035)
      ..color = accent.withValues(alpha: 0.42);
    final fill = Paint()..color = accent.withValues(alpha: 0.16);
    switch (pattern) {
      case .plain:
        break;
      case .waves:
        _waves(canvas, size, unit, line);
      case .scales:
        _scales(canvas, size, unit, line, base, deep);
      case .stars:
        _stars(canvas, size, unit);
      case .compass:
        _compass(canvas, size, line, fill);
      case .diamonds:
        for (var x = -size.height; x < size.width + unit; x += unit) {
          canvas
            ..drawLine(Offset(x, 0), Offset(x + size.height, size.height), line)
            ..drawLine(
              Offset(x + size.height, 0),
              Offset(x, size.height),
              line,
            );
        }
      case .rays:
        _rays(canvas, size, fill);
      case .planks:
        _planks(canvas, size, unit, line, fill);
      case .shards:
        InkMat(canvas, size, color).shards();
      case .impact:
        InkMat(canvas, size, color).impact();
      case .splash:
        InkMat(canvas, size, color).splash();
      case .speed:
        InkMat(canvas, size, color).speed();
      case .checkers:
        InkMat(canvas, size, color).checkers();
      case .torn:
        InkMat(canvas, size, color).torn();
      case .bigStars:
        InkMat(canvas, size, color).bigStars();
      case .panels:
        InkMat(canvas, size, color).panels();
    }
    if (isSleeve) _frame(canvas, size, accent, base);
    canvas.restore();
  }

  static void _waves(Canvas canvas, Size size, double unit, Paint line) {
    for (var y = 0.0; y < size.height + unit; y += unit * 0.5) {
      final path = Path()..moveTo(-unit, y);
      final isEven = (y / unit * 2).round().isEven;
      for (var x = isEven ? -unit : -unit * 2; x < size.width; x += unit * 2) {
        path
          ..moveTo(x, y)
          ..quadraticBezierTo(x + unit * 0.5, y - unit * 0.5, x + unit, y)
          ..quadraticBezierTo(x + unit * 1.5, y + unit * 0.5, x + unit * 2, y);
      }
      canvas.drawPath(path, line);
    }
  }

  static void _scales(
    Canvas canvas,
    Size size,
    double unit,
    Paint line,
    Color base,
    Color deep,
  ) {
    final radius = unit * 0.5;
    final inside = Paint()..color = Color.lerp(base, deep, 0.5)!;
    // From the bottom, so that each row covers half of the one below it.
    final rows = (size.height / radius).ceil() + 2;
    for (var row = rows; row >= -1; row--) {
      final start = row.isEven ? 0.0 : radius;
      for (var x = start; x < size.width + radius; x += radius * 2) {
        final center = Offset(x, row * radius);
        canvas
          ..drawCircle(center, radius, inside)
          ..drawCircle(center, radius, line)
          ..drawCircle(center, radius * 0.6, line);
      }
    }
  }

  void _stars(Canvas canvas, Size size, double unit) {
    // The same sky each time.
    final random = math.Random(11);
    final count = (size.width * size.height / (unit * unit) * 5).round();
    for (var i = 0; i < count.clamp(20, 400); i++) {
      final center = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final glow = random.nextDouble();
      final paint = Paint()
        ..color = color.accent.withValues(alpha: 0.25 + glow * 0.6);
      if (i % 9 == 0) {
        canvas.drawPath(_star(center, unit * (0.1 + glow * 0.14), 4), paint);
      } else {
        canvas.drawCircle(center, unit * (0.012 + glow * 0.022), paint);
      }
    }
  }

  static void _compass(Canvas canvas, Size size, Paint line, Paint fill) {
    final center = size.center(.zero);
    final radius = size.shortestSide * 0.44;
    for (final part in const [1.0, 0.92, 0.55]) {
      canvas.drawCircle(center, radius * part, line);
    }
    for (var i = 0; i < 32; i++) {
      final way = Offset.fromDirection(i * math.pi / 16);
      canvas.drawLine(
        center + way * radius * 0.92,
        center + way * radius * (i % 4 == 0 ? 0.8 : 0.87),
        line,
      );
    }
    final small = _star(center, radius * 0.6, 4, turn: math.pi / 4);
    final large = _star(center, radius * 0.86, 4);
    canvas
      ..drawPath(small, fill)
      ..drawPath(small, line)
      ..drawPath(large, fill)
      ..drawPath(large, line);
  }

  static void _rays(Canvas canvas, Size size, Paint fill) {
    final from = Offset(size.width / 2, size.height * 1.05);
    final length = size.width + size.height;
    const parts = 28;
    for (var i = 0; i < parts; i += 2) {
      final start = from + Offset.fromDirection(-math.pi * i / parts, length);
      final end =
          from + Offset.fromDirection(-math.pi * (i + 1) / parts, length);
      canvas.drawPath(Path()..addPolygon([from, start, end], true), fill);
    }
  }

  static void _planks(
    Canvas canvas,
    Size size,
    double unit,
    Paint line,
    Paint fill,
  ) {
    for (var row = 0; row * unit < size.height; row++) {
      final y = row * unit;
      if (row.isOdd) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, unit), fill);
      }
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      for (var x = unit * (1 + row * 1.7 % 4); x < size.width; x += unit * 4) {
        canvas.drawLine(Offset(x, y), Offset(x, y + unit), line);
      }
    }
  }

  /// A line along the edge and a sign in the middle, as on the back of a card.
  static void _frame(Canvas canvas, Size size, Color accent, Color base) {
    final width = size.width;
    final center = size.center(.zero);
    final stroke = Paint()
      ..style = .stroke
      ..strokeWidth = math.max(0.6, width * 0.022)
      ..color = accent;
    final sign = _star(center, width * 0.2, 4);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(width * 0.08),
          .circular(width * 0.05),
        ),
        stroke,
      )
      ..drawCircle(center, width * 0.24, Paint()..color = base)
      ..drawCircle(center, width * 0.24, stroke)
      ..drawPath(sign, Paint()..color = accent);
  }

  static Path _star(
    Offset center,
    double radius,
    int points, {
    double turn = 0,
  }) => Path()
    ..addPolygon([
      for (var i = 0; i < points * 2; i++)
        center +
            Offset.fromDirection(
              turn - math.pi / 2 + i * math.pi / points,
              i.isEven ? radius : radius * 0.3,
            ),
    ], true);

  @override
  bool shouldRepaint(_DesignPainter old) =>
      old.pattern != pattern || old.color != color || old.kind != kind;
}

/// A playmat below [child], or below nothing of its own if [design] is `null`.
///
/// It keeps its place in the tree, so that nothing on the table starts anew
/// when the player chooses another one.
class const OnMat({
  required final LookDesign? design,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Stack(
    fit: .passthrough,
    children: [
      if (design case final design?)
        Positioned.fill(
          child: DesignPaint(design: design, kind: .mat),
        ),
      child,
    ],
  );
}
