import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/player_look.dart';
import '../look/player_looks.dart';
import 'look_tile.dart';

/// Where everything of a match is on a wide page, each as a small drawing.
class const TableLayoutOptions({required final PlayerLooks looks, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: looks,
    builder: (context, _) {
      final chosen = looks.look.layout;
      return Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final layout in TableLayout.values)
                LookTile(
                  id: 'corsair_table_layout_${layout.name}',
                  text: layout.label,
                  size: const Size(168, 96),
                  isChosen: layout == chosen,
                  onPressed: () =>
                      looks.look = looks.look.copyWith(layout: layout),
                  child: CustomPaint(
                    painter: _LayoutPainter(
                      layout,
                      ground: context.colors.ground,
                      mat: context.colors.sunken,
                      line: context.colors.lineStrong,
                      card: context.colors.inkSoft,
                      mark: context.colors.brand,
                    ),
                  ),
                ),
            ],
          ),
          Text(
            '${chosen.note}. Phones, small windows, replays, and matches that '
            'you only watch always have the large cards.',
            style: context.texts.small.copyWith(color: context.colors.inkSoft),
          ),
        ],
      );
    },
  );
}

/// A table from far away: only where the cards, the hand, and the log are.
class const _LayoutPainter(
  final TableLayout layout, {
  required final Color ground,
  required final Color mat,
  required final Color line,
  required final Color card,
  required final Color mark,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = ground)
      // All below is for this size.
      ..scale(size.width / 168, size.height / 96);
    void box(double x, double y, double width, double height, Color color) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, width, height),
            const Radius.circular(1.5),
          ),
          Paint()..color = color,
        );
    void hand(double x, double step, double y, double width) {
      for (var i = 0; i < 5; i++) {
        box(x + i * step, y, width, width * 1.4, mark);
      }
    }

    switch (layout) {
      case .wide:
        for (final y in const [2.0, 37.0]) {
          box(2, y, 164, 33, mat);
          for (var i = 0; i < 8; i++) {
            box(16 + i * 17.4, y + 6, 15, 21, i == 3 || i > 5 ? line : card);
          }
        }
        hand(45, 16, 73, 14.5);
      case .playmats:
        for (final isMine in const [false, true]) {
          // The mat at the top is the same, turned around.
          void place(double x, double y, double width, double height, Color c) {
            box(
              isMine ? 42 + x : 126 - x - width,
              isMine ? 49 + y : 47 - y - height,
              width,
              height,
              c,
            );
          }

          box(42, isMine ? 49 : 2, 84, 45, mat);
          place(3, 3, 13, 22, line);
          for (var i = 0; i < 5; i++) {
            place(20 + i * 12.4, 3, 10.5, 14.7, i < 3 ? card : line);
          }
          place(44.8, 20, 10.5, 14.7, mark);
          place(69.6, 20, 10.5, 14.7, line);
          place(20, 37, 46, 6, line);
        }
        hand(3, 6, 78, 10.5);
        box(130, 16, 35, 62, mat);
        for (var i = 0; i < 6; i++) {
          box(134, 21 + i * 9, i.isEven ? 26 : 18, 2.5, line);
        }
        box(130, 83, 35, 10, mark);
    }
  }

  @override
  bool shouldRepaint(_LayoutPainter oldDelegate) =>
      oldDelegate.layout != layout ||
      oldDelegate.ground != ground ||
      oldDelegate.mat != mat ||
      oldDelegate.line != line ||
      oldDelegate.card != card ||
      oldDelegate.mark != mark;
}
