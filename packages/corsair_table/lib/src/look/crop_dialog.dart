import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_tile.dart';
import 'design_paint.dart';
import 'player_look.dart';
import 'player_looks.dart';

/// Lets the player choose which part of their picture [id] shows as a [kind].
/// Gives `false` if the device has no room to keep that.
Future<bool?> showCropDialog(
  BuildContext context,
  PlayerLooks looks, {
  required String id,
  required LookKind kind,
}) => showRealmDialog<bool>(
  context: context,
  canDismiss: false, // A drag can end beside it.
  builder: (_) => _CropDialog(looks: looks, id: id, kind: kind),
);

class const _CropDialog({
  required final PlayerLooks looks,
  required final String id,
  required final LookKind kind,
}) extends StatefulWidget {
  @override
  State<_CropDialog> createState() => _CropDialogState();
}

class _CropDialogState extends State<_CropDialog> {
  late PictureCrop _crop = widget.looks.cropOf(widget.id);

  /// What it was when two fingers came down.
  double _zoomBefore = 1;

  /// How wide the place of the picture is for its height. That of a mat is about
  /// the one of the table on this screen.
  double _shapeOn(Size screen) {
    if (widget.kind == .sleeve) return 1 / BoardCardTile.ratio;
    final half = screen.width > screen.height ? 4.48 : 1.4;
    return widget.looks.look.isOneMat ? half / 2 : half;
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.looks.imageOf(widget.id);
    const damaged = Text(
      'This picture is damaged. Delete it and add it again.',
    );
    return RealmDialog(
      key: const ValueKey('corsair_crop'),
      maxWidth: 680,
      fillsWidth: true,
      title: const Text('Crop your picture'),
      content: image == null
          ? damaged
          : LoadedPicture(
              image: image,
              fallback: damaged,
              builder: (picture) => LayoutBuilder(
                builder: (context, box) =>
                    _content(context, picture, box.maxWidth),
              ),
            ),
      actions: [
        for (final (name, label, build, close) in [
          ('cancel', 'Cancel', RealmButton.quiet, () => null),
          (
            'done',
            'Done',
            RealmButton.new,
            () => widget.looks.crop(widget.id, _crop),
          ),
        ])
          Semantics(
            identifier: 'corsair_crop_$name',
            child: build(
              key: ValueKey('corsair_crop_$name'),
              onPressed: () => Navigator.pop(context, close()),
              child: Text(label),
            ),
          ),
      ],
    );
  }

  Widget _content(BuildContext context, ui.Image picture, double width) {
    final screen = MediaQuery.sizeOf(context);
    final shape = _shapeOn(screen);
    final area = Size(width, (screen.height * 0.4).clamp(160, 360));
    // Around it is some of what does not show.
    final room = Size(area.width - 32, area.height - 32);
    final frame = Size(
      math.min(room.width, room.height * shape),
      math.min(room.height, room.width / shape),
    );
    final whole = Size(picture.width.toDouble(), picture.height.toDouble());
    void change(PictureCrop crop) =>
        setState(() => _crop = crop.within(whole, frame));
    void zoomBy(double factor) =>
        change(_crop.copyWith(zoom: _crop.zoom * factor));

    // How far the middle can go to each side.
    final part = _crop.partOf(whole, frame);
    final least = Offset(
      part.width / whole.width / 2,
      part.height / whole.height / 2,
    );
    double at(int step, double least) =>
        least + (1 - least * 2) * step / _steps;
    int stepOf(double middle, double least) => least > 0.499
        ? _steps ~/ 2
        : ((middle - least) / (1 - least * 2) * _steps).round().clamp(
            0,
            _steps,
          );
    final now = _crop.within(whole, frame);
    Widget slider(
      String name,
      String label,
      int value,
      ValueChanged<int>? onChanged,
    ) => Column(
      crossAxisAlignment: .stretch,
      children: [
        ExcludeSemantics(child: Text(label)),
        Semantics(
          identifier: 'corsair_crop_$name',
          child: RealmSlider(
            key: ValueKey('corsair_crop_$name'),
            label: label,
            value: value,
            max: _steps,
            onChanged: onChanged,
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Text(
          widget.kind == .sleeve
              ? 'Drag the picture, and zoom in or out.'
              : 'Drag the picture, and zoom in or out. On another screen, a '
                    'bit more or less of it can show.',
        ),
        Semantics(
          label: 'Your picture',
          image: true,
          child: Listener(
            onPointerSignal: (event) =>
                GestureBinding.instance.pointerSignalResolver.register(
                  event,
                  (event) => switch (event) {
                    PointerScrollEvent(:final scrollDelta) => zoomBy(
                      math.exp(-scrollDelta.dy / 400),
                    ),
                    PointerScaleEvent(:final scale) => zoomBy(scale),
                    _ => null,
                  },
                ),
            child: RawGestureDetector(
              key: const ValueKey('corsair_crop_area'),
              behavior: .opaque,
              gestures: {
                _DragAndPinch:
                    GestureRecognizerFactoryWithHandlers<_DragAndPinch>(
                      _DragAndPinch.new,
                      (recognizer) => recognizer
                        ..onStart = ((_) => _zoomBefore = _crop.zoom)
                        ..onUpdate = (details) {
                          final moved = _crop.copyWith(
                            zoom: _zoomBefore * details.scale,
                          );
                          final seen = moved.partOf(whole, frame);
                          final perPixel = seen.width / frame.width;
                          final by = details.focalPointDelta * perPixel;
                          change(
                            moved.copyWith(
                              x: moved.x - by.dx / whole.width,
                              y: moved.y - by.dy / whole.height,
                            ),
                          );
                        },
                    ),
              },
              child: ClipRRect(
                borderRadius: .circular(8),
                child: CustomPaint(
                  size: area,
                  painter: _CropPainter(
                    picture: picture,
                    part: part,
                    frame: frame,
                    ground: context.colors.sunken,
                  ),
                ),
              ),
            ),
          ),
        ),
        slider(
          'zoom',
          'Zoom',
          ((_crop.zoom - 1) / (PictureCrop.maxZoom - 1) * _steps).round(),
          (step) => change(
            _crop.copyWith(zoom: 1 + (PictureCrop.maxZoom - 1) * step / _steps),
          ),
        ),
        // For those who cannot drag.
        slider(
          'x',
          'Left or right',
          stepOf(now.x, least.dx),
          least.dx > 0.499
              ? null
              : (step) => change(_crop.copyWith(x: at(step, least.dx))),
        ),
        slider(
          'y',
          'Up or down',
          stepOf(now.y, least.dy),
          least.dy > 0.499
              ? null
              : (step) => change(_crop.copyWith(y: at(step, least.dy))),
        ),
      ],
    );
  }

  static const _steps = 20;
}

/// Takes each touch at once, so that a drag moves the picture and does not
/// scroll the dialog.
class _DragAndPinch extends ScaleGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(.accepted);
  }
}

/// The whole picture, darker where it does not show.
class const _CropPainter({
  required final ui.Image picture,
  required final Rect part,
  required final Size frame,
  required final Color ground,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    final hole = Rect.fromCenter(
      center: area.center,
      width: frame.width,
      height: frame.height,
    );
    final scale = frame.width / part.width;
    final whole = Size(picture.width.toDouble(), picture.height.toDouble());
    canvas
      ..drawRect(area, Paint()..color = ground)
      ..drawImageRect(
        picture,
        Offset.zero & whole,
        (hole.topLeft - part.topLeft * scale) & whole * scale,
        Paint()..filterQuality = .medium,
      )
      ..drawPath(
        Path()
          ..fillType = .evenOdd
          ..addRect(area)
          ..addRect(hole),
        Paint()..color = const Color(0xA6000000),
      )
      // Both can be seen on any picture.
      ..drawRect(
        hole.inflate(1),
        Paint()
          ..style = .stroke
          ..strokeWidth = 4
          ..color = const Color(0xFF000000),
      )
      ..drawRect(
        hole,
        Paint()
          ..style = .stroke
          ..strokeWidth = 2
          ..color = const Color(0xFFFFFFFF),
      );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.picture != picture ||
      old.part != part ||
      old.frame != frame ||
      old.ground != ground;
}
