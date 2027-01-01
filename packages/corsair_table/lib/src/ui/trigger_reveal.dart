part of 'table_effects.dart';

/// A card whose trigger a player uses, as a bang across both boards: the card
/// bursts out of the Life, large, with who uses it and what it does. After that
/// it goes [to] where it is.
class const _TriggerReveal({
  required final CardDefinition card,
  required final GameWords words,

  /// Who uses it, or [namelessPlayer].
  required final String by,

  /// Whether it belongs to the side at the bottom of the table.
  required final bool isMine,

  /// Where both boards are.
  required final Rect boards,
  required final Rect? from,
  required final Rect? to,
  required final Duration time,
  required final Duration delay,
  required final ValueChanged<Widget> onStart,
  required final ValueChanged<Widget> onDone,
  super.key,
}) extends _ToRead {
  @override
  Widget build(BuildContext context) {
    final isStill = MediaQuery.disableAnimationsOf(context);
    final plan = boards.width > boards.height * 1.2 ? _wide : _tall;
    final scale = math.min(
      1.2,
      math.min(
        boards.width * 0.96 / plan.size.width,
        boards.height * 0.96 / plan.size.height,
      ),
    );
    // Where the card is in the middle of its flight, on the page.
    final rest =
        boards.center +
        (plan.card.center - plan.size.center(Offset.zero)) * scale;
    final width = plan.card.width;
    final face = BoardCardTile(definition: card, words: words, width: width);
    final back = CardBackTile(
      isMine: isMine,
      width: width,
      height: BoardCardTile.heightFor(width),
    );
    final word = FittedBox(
      fit: .scaleDown,
      child: Transform.rotate(
        angle: -0.05,
        child: Padding(
          // Room for the outline.
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: BannerLetters(
            text: '${words.trigger.toUpperCase()}!',
            color: InkColors.white,
            size: 130,
          ),
        ),
      ),
    );
    final says = FittedBox(
      fit: .scaleDown,
      alignment: .topCenter,
      child: _saying(plan.text.width),
    );
    // How far something is that goes on between two milliseconds.
    double at(double t, int begin, int end, [Curve curve = Curves.linear]) =>
        isStill
        ? (t > 0 ? 1 : 0)
        : _part(
            t,
            begin / time.inMilliseconds,
            end / time.inMilliseconds,
            curve,
          );
    final end = time.inMilliseconds;
    return _Once(
      delay: delay,
      duration: time,
      isToRead: true,
      onStart: () => onStart(this),
      onDone: () => onDone(this),
      builder: (context, t) {
        final off = isStill ? 0.0 : at(t, end - 320, end, Curves.easeInCubic);
        final up = at(t, 0, 340, Curves.easeOutBack);
        // From -1, its back, to 1, its face.
        final turn = at(t, 60, 280) * 2 - 1;
        final bang = at(t, 240, 460, Curves.easeOutBack);
        final slam = at(t, 340, 520, Curves.easeOutCubic);
        final slide = at(t, 480, 720, Curves.easeOutCubic);
        Offset away(Rect? place) =>
            place == null ? Offset.zero : (place.center - rest) / scale;
        return Positioned.fromRect(
          rect: boards,
          child: Opacity(
            opacity: at(t, 0, 60),
            child: Stack(
              fit: .expand,
              clipBehavior: .none,
              children: [
                Opacity(
                  opacity: at(t, 0, 160) * (1 - off),
                  child: ClipRect(
                    child: CustomPaint(
                      painter: _SpeedLines(
                        middle: rest - boards.topLeft,
                        free: _reach * scale * 1.1,
                        turn: isStill ? 0 : 0.12 * t,
                      ),
                    ),
                  ),
                ),
                OverflowBox(
                  minWidth: 0,
                  minHeight: 0,
                  maxWidth: .infinity,
                  maxHeight: .infinity,
                  child: Transform.scale(
                    scale: scale,
                    child: SizedBox.fromSize(
                      size: plan.size,
                      child: Stack(
                        clipBehavior: .none,
                        children: [
                          Positioned.fromRect(
                            rect: plan.card,
                            child: Opacity(
                              opacity: 1 - off,
                              child: Transform.scale(
                                scale: bang * (1 + 0.15 * off),
                                child: const CustomPaint(
                                  painter: InkBurst(
                                    reach: _reach,
                                    color: InkColors.yellow,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned.fromRect(
                            rect: plan.card,
                            child: Transform.translate(
                              offset: away(from) * (1 - up) + away(to) * off,
                              child: Transform.scale(
                                scaleX:
                                    math.max(0.05, turn.abs()) *
                                    (0.3 + 0.7 * up) *
                                    (1 - 0.7 * off),
                                scaleY: (0.3 + 0.7 * up) * (1 - 0.7 * off),
                                child: Opacity(
                                  opacity: 1 - (to == null ? off : 0.4 * off),
                                  child: turn < 0 ? back : face,
                                ),
                              ),
                            ),
                          ),
                          Positioned.fromRect(
                            rect: plan.word,
                            child: Opacity(
                              opacity: slam * (1 - off),
                              child: Transform.scale(
                                scale: 2 - slam,
                                child: word,
                              ),
                            ),
                          ),
                          Positioned.fromRect(
                            rect: plan.text,
                            child: Opacity(
                              opacity: slide * (1 - off),
                              child: Transform.translate(
                                offset: Offset(80 * (1 - slide), 0),
                                child: says,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Who uses which card, and what that does.
  Widget _saying(double width) {
    final verb = by == namelessPlayer ? 'use' : 'uses';
    final does = triggerTextOf(card, words);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: SizedBox(
        width: width - 24,
        child: InkPlate(
          accent: InkColors.yellow,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
          child: InkTheme(
            builder: (context) => Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                Text(
                  '$by $verb ${card.nameWithId}',
                  key: const ValueKey('corsair_trigger_text'),
                  style: context.texts.title.copyWith(
                    fontSize: 27,
                    color: InkColors.white,
                  ),
                ),
                if (does.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  EffectText(
                    does,
                    words: words,
                    style: context.texts.body.copyWith(
                      fontSize: 23,
                      color: InkColors.white,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// How far the spikes behind the card reach.
  static const _reach = 345.0;

  // On a wide table the words are beside the card, or it would be small.
  static final _TriggerPlan _wide = (
    size: const Size(1000, 530),
    card: _cardAt(const Offset(215, 265), 340),
    word: const Rect.fromLTWH(420, 30, 570, 180),
    text: const Rect.fromLTWH(430, 220, 560, 290),
  );
  static final _TriggerPlan _tall = (
    size: const Size(480, 850),
    card: _cardAt(const Offset(240, 370), 320),
    word: const Rect.fromLTWH(0, 0, 480, 140),
    text: const Rect.fromLTWH(0, 610, 480, 240),
  );

  static Rect _cardAt(Offset middle, double width) => Rect.fromCenter(
    center: middle,
    width: width,
    height: BoardCardTile.heightFor(width),
  );
}

/// Where the parts of a [_TriggerReveal] are, before it is made to fit.
typedef _TriggerPlan = ({Size size, Rect card, Rect word, Rect text});

/// Lines that all point at the [middle] of a dark sheet, as in a manga when
/// something happens at once. They leave a circle [free].
class const _SpeedLines({
  required final Offset middle,
  required final double free,
  required final double turn,
}) extends CustomPainter {
  static const _count = 44;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = BannerColors.dark.withValues(alpha: 0.78),
    );
    final far = size.width + size.height;
    canvas.drawBands(
      [for (var i = 0; i < _count; i++) _line(i, far)],
      InkColors.yellow.withValues(alpha: 0.75),
      feather: 1,
    );
  }

  List<BandStop> _line(int index, double far) {
    // No two of them are as long or as wide.
    final angle = (index + 0.4 * math.sin(index * 5.3)) * 2 * math.pi / _count;
    final out = Offset.fromDirection(angle + turn);
    final side = Offset(-out.dy, out.dx);
    final start = free * (1.15 + 0.35 * math.sin(index * 2.7));
    final half = far * (0.014 + 0.01 * math.sin(index * 3.9));
    return [
      (at: middle + out * start, side: side, left: 0, right: 0),
      (at: middle + out * far, side: side, left: half, right: half),
    ];
  }

  @override
  bool shouldRepaint(_SpeedLines old) =>
      old.middle != middle || old.free != free || old.turn != turn;
}
