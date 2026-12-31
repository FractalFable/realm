import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../table_changes.dart';
import '../ui/energy_moves.dart';
import '../ui/energy_pool_art.dart';
import 'player_look.dart';
import 'player_looks.dart';

/// Lets the player choose what is seen when Energy is gained or returned.
class const EnergyMoveOptions({
  required final PlayerLooks looks,

  /// What the operator calls Energy.
  required final String label,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: looks,
    builder: (context, _) => Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final style in EnergyMoveStyle.values)
              _Choice(
                style: style,
                giving: looks.look.energyGiving,
                label: label,
                isChosen: style == looks.look.energyMoves,
                onPressed: () =>
                    looks.look = looks.look.copyWith(energyMoves: style),
              ),
          ],
        ),
        Text(
          'What you see when either player gets $label, also at the start of a '
          'turn, or returns some. Choose one to see both.',
          style: context.texts.body.copyWith(color: context.colors.inkSoft),
        ),
      ],
    ),
  );
}

class const _Choice({
  required final EnergyMoveStyle style,
  required final EnergyGiving giving,
  required final String label,
  required final bool isChosen,
  required final VoidCallback onPressed,
}) extends StatefulWidget {
  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> with SingleTickerProviderStateMixin {
  static const _size = Size(172, 117);

  /// The gain, and then the return.
  late final _show = AnimationController(
    vsync: this,
    duration: EnergyMovePainter.timeOf(widget.style) * 2,
  );

  @override
  void dispose() {
    _show.dispose();
    super.dispose();
  }

  void _press() {
    widget.onPressed();
    if (!MediaQuery.disableAnimationsOf(context)) _show.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final id = 'corsair_energy_moves_${widget.style.name}';
    final corners = BorderRadius.circular(8);
    return Semantics(
      identifier: id,
      child: RealmPressable(
        key: ValueKey(id),
        onPressed: _press,
        selected: widget.isChosen,
        corners: corners,
        child: SizedBox(
          width: _size.width,
          child: Column(
            spacing: 4,
            children: [
              Container(
                height: _size.height,
                width: _size.width,
                foregroundDecoration: BoxDecoration(
                  borderRadius: corners,
                  border: Border.all(
                    color: widget.isChosen ? colors.brand : colors.lineStrong,
                    width: widget.isChosen ? 3 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: corners,
                  child: AnimatedBuilder(
                    animation: _show,
                    builder: (context, _) => CustomPaint(
                      painter: _SamplePainter(
                        style: widget.style,
                        giving: widget.giving,
                        label: widget.label,
                        ground: colors.sunken,
                        place: colors.lineStrong.withValues(alpha: 0.4),
                        progress: _show.isAnimating ? _show.value : null,
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                widget.style.label,
                textAlign: .center,
                style: context.texts.small.copyWith(
                  color: widget.isChosen ? colors.brand : colors.ink,
                  fontWeight: widget.isChosen ? .w700 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The side of one player, small, with what happens to its Energy.
class const _SamplePainter({
  required final EnergyMoveStyle style,
  required final EnergyGiving giving,
  required final String label,
  required final Color ground,
  required final Color place,

  /// How far the gain and the return are, or `null` for one moment of a gain.
  required final double? progress,
}) extends CustomPainter {
  /// As large as a part of a real table.
  static const _page = Size(560, 381);

  static const _gain = EnergyMove(isGain: true, amount: 2, left: 3);
  static const _loss = EnergyMove(isGain: false, amount: 1, left: 4);

  /// When most of each can be seen.
  double get _still => switch (style) {
    .bang || .board => 0.45,
    .deck => 0.35,
  };

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = ground)
      ..scale(size.width / _page.width, size.height / _page.height);
    for (var i = 0; i < 3; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(190 + i * 130, 40, 112, 157),
          const Radius.circular(8),
        ),
        Paint()..color = place,
      );
    }
    const picture = Rect.fromLTWH(28, 78, 120, 78);
    final now = (progress ?? _still / 2) * 2;
    final (move, count) = now < 1 ? (_gain, 7) : (_loss, 6);
    paintEnergyPool(
      canvas,
      picture,
      look: giving.hasPool ? giving : .boom,
      count: count,
      total: count,
    );
    EnergyMovePainter(
      style: style,
      move: move,
      active: count,
      total: count,
      places: EnergyMovePlaces(
        energy: picture.expandToInclude(const Rect.fromLTWH(28, 160, 120, 34)),
        picture: picture,
        side: const Rect.fromLTWH(0, 0, 560, 236),
        isMine: true,
      ),
      look: giving,
      deckLabel: '$label deck',
      progress: now % 1,
    ).paint(canvas, _page);
  }

  @override
  bool shouldRepaint(_SamplePainter old) =>
      old.progress != progress ||
      old.style != style ||
      old.giving != giving ||
      old.label != label ||
      old.ground != ground ||
      old.place != place;
}
