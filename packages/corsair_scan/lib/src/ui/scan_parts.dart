import 'dart:ui' as ui;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_vision/corsair_vision.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Draws the picture of a card, or [fallback] while there is none. The app gives
/// one, because this package cannot see the widgets of the catalog.
typedef ScanArtBuilder = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
);

final BorderRadius _corners = .circular(6);

/// All of [card] in the shape of a card, or its name where it has no picture.
class const ScanCardFace({
  required final CardDefinition card,
  required final ScanArtBuilder? art,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final fallback = ColoredBox(
      color: colors.surface,
      child: Padding(
        padding: const .all(6),
        child: Center(
          child: Text(
            card.nameWithId,
            textAlign: .center,
            maxLines: 5,
            overflow: .ellipsis,
            style: texts.small,
          ),
        ),
      ),
    );
    return AspectRatio(
      aspectRatio: cardShape,
      child: DecoratedBox(
        position: .foreground,
        decoration: BoxDecoration(
          borderRadius: _corners,
          border: Border.all(color: colors.line),
        ),
        child: ClipRRect(
          borderRadius: _corners,
          child: ExcludeSemantics(
            child: art?.call(context, card, fallback) ?? fallback,
          ),
        ),
      ),
    );
  }
}

/// The player's picture, or only its [area], as large as there is room.
class const ScanPicture({
  required final ui.Image picture,

  /// The part to show, or `null` for all of it.
  final Area? area,

  /// Parts that get a frame.
  final List<Area> marked = const [],
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final part = switch (area) {
      final area? => Rect.fromLTWH(
        area.left,
        area.top,
        area.width,
        area.height,
      ).intersect(_whole),
      null => _whole,
    };
    return AspectRatio(
      aspectRatio: part.width / part.height,
      child: CustomPaint(
        painter: _PicturePainter(
          picture: picture,
          part: part,
          marked: marked,
          color: context.colors.brand,
        ),
      ),
    );
  }

  Rect get _whole =>
      Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble());
}

class const _PicturePainter({
  required final ui.Image picture,
  required final Rect part,
  required final List<Area> marked,
  required final Color color,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      picture,
      part,
      Offset.zero & size,
      Paint()..filterQuality = .medium,
    );
    final scale = size.width / part.width;
    final frame = Paint()
      ..style = .stroke
      ..strokeWidth = 3
      ..color = color;
    for (final area in marked) {
      canvas.drawRect(
        Rect.fromLTWH(
          (area.left - part.left) * scale,
          (area.top - part.top) * scale,
          area.width * scale,
          area.height * scale,
        ),
        frame,
      );
    }
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      picture != old.picture ||
      part != old.part ||
      marked != old.marked ||
      color != old.color;
}

/// A button whose [name] is its key and its identifier.
Widget scanButton(
  String name,
  String label,
  RealmButton Function({
    required VoidCallback? onPressed,
    required Widget child,
    Key? key,
    Widget? icon,
  })
  kind,
  VoidCallback? onPressed, {
  IconData? icon,
}) => Semantics(
  identifier: name,
  child: kind(
    key: ValueKey(name),
    onPressed: onPressed,
    icon: icon == null ? null : Icon(icon),
    child: Text(label),
  ),
);
