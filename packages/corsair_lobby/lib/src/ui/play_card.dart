import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'lobby_scenes.dart';
import 'solo_setup_dialog.dart';

/// Draws the artwork of a card, or [fallback] while there is none to show.
/// [alignment] is the part that shows where the place is not as high as a card.
///
/// The app gives one to the lobby, because this package cannot see the
/// catalog's widgets.
typedef LobbyArtBuilder = Widget Function(
  BuildContext context,
  CardDefinition card,
  Widget fallback,
  Alignment alignment,
);

/// A solo mode with a screen of its own.
@immutable
class const SoloMode({
  /// Key and identifier of its tile: `corsair_mode_<name>_button`.
  required final String name,

  /// The picture on the tile.
  required final LobbyScene scene,

  /// What the tile says.
  required final String label,

  /// For whom this is, in a sentence.
  required final String hint,

  /// Opens the mode.
  required final VoidCallback onOpen,
});

/// The deck that the player takes to the table, large and with the picture of
/// its Leader, and the [actions] that start a match with it.
class const PlayHero({
  /// The deck, or `null` if none is ready to play.
  required final SavedDeckDto? deck,

  /// The Leader of [deck], if the cards are known.
  required final CardDefinition? leader,

  /// What the game calls its parts.
  required final GameWords words,

  /// Draws the picture of [leader].
  required final LobbyArtBuilder? art,

  /// Whether the picture is above the text instead of beside it.
  required final bool isNarrow,

  /// The height that this has at least.
  required final double minHeight,

  /// Shown instead of the Leader if there is no [deck].
  required final Widget notice,

  /// The controls, from the top to the bottom.
  required final List<Widget> actions,

  /// Quiet buttons below the [actions], for what goes with the deck.
  required final Widget links,
  super.key,
}) extends StatelessWidget {
  /// The room beside the label of a quiet button, which nobody sees.
  static const _linkInset = 14.0;

  /// How much of the card the picture takes in ink.
  static const _inkPicture = 0.66;

  /// Where the slab of ink ends at its narrow lower edge, on a card of [width].
  /// No text may go farther to the right.
  @visibleForTesting
  static double slabEnd(double width) =>
      width * (1 - _inkPicture + _inkPicture * _SlabPainter._bottom);

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness, :isInk) = RealmStyle.of(
      context,
    );
    final deck = this.deck;
    final accent = switch (leader?.colors.firstOrNull) {
      final color? => soloColorAccent(color, brightness),
      null => colors.brand,
    };
    final base = Color.lerp(colors.surface, accent, 0.05)!;
    final fade = LinearGradient(
      begin: isNarrow ? .bottomCenter : .centerLeft,
      end: isNarrow ? .topCenter : .centerRight,
      // Slow at both ends, so that no edge shows.
      colors: [
        for (final alpha in const [1.0, 0.94, 0.72, 0.36, 0.1, 0.0])
          base.withValues(alpha: alpha),
      ],
      stops: const [0, 0.14, 0.27, 0.42, 0.56, 0.7],
    );
    final picture = Stack(
      fit: .expand,
      clipBehavior: .none,
      children: [
        LeaderPicture(
          leader: leader,
          art: art,
          // About where the faces are.
          alignment: Alignment(0, isNarrow ? -0.5 : -0.72),
        ),
        // A little larger, or the edge of the picture shines through.
        Positioned(
          left: -1,
          top: -1,
          right: -1,
          bottom: -1,
          child: isInk
              ? CustomPaint(
                  painter: _SlabPainter(
                    color: colors.surface,
                    accent: colors.splash,
                    edge: colors.ink,
                    isNarrow: isNarrow,
                  ),
                )
              : DecoratedBox(decoration: BoxDecoration(gradient: fade)),
        ),
      ],
    );
    final inset = isNarrow ? 16.0 : 32.0;
    final text = Padding(
      padding: .fromLTRB(
        inset - _linkInset,
        isNarrow ? 0 : 28,
        inset - _linkInset,
        isNarrow ? 12 : 28,
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 6,
        children: [
          Padding(
            padding: const .symmetric(horizontal: _linkInset),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              spacing: 6,
              children: [
                if (deck != null) Text('Your deck', style: texts.small),
                Semantics(
                  header: true,
                  child: Text(
                    deck?.name ?? 'Play',
                    key: const ValueKey('corsair_lobby_deck_name'),
                    style: switch (isNarrow) {
                      true => texts.title,
                      false when isInk => texts.display.copyWith(fontSize: 68),
                      false => texts.display,
                    },
                  ),
                ),
                if (deck == null)
                  notice
                else
                  LeaderLine(deck: deck, leader: leader, words: words),
                const SizedBox(height: 6),
                ...actions,
              ],
            ),
          ),
          links,
        ],
      ),
    );
    return RealmCard(
      key: const ValueKey('corsair_lobby_deck_card'),
      child: ColoredBox(
        color: isInk ? colors.surface : base,
        child: isNarrow
            ? Column(
                crossAxisAlignment: .stretch,
                children: [
                  SizedBox(height: 132, child: picture),
                  text,
                ],
              )
            : ConstrainedBox(
                constraints: BoxConstraints(minHeight: minHeight),
                child: Stack(
                  alignment: .centerLeft,
                  children: [
                    Positioned.fill(
                      child: FractionallySizedBox(
                        alignment: .centerRight,
                        widthFactor: isInk ? _inkPicture : 0.64,
                        child: picture,
                      ),
                    ),
                    FractionallySizedBox(widthFactor: 0.5, child: text),
                  ],
                ),
              ),
      ),
    );
  }
}

/// The slab of ink that the text stands on. It cuts into the picture beside it,
/// or below it if there is little room.
class const _SlabPainter({
  required final Color color,
  required final Color accent,
  required final Color edge,
  required final bool isNarrow,
}) extends CustomPainter {
  /// The lower end of the slab, as a part of the picture. The text is in the
  /// left half of the card, so the slab goes a little farther.
  static const _bottom = 0.245;

  @override
  void paint(Canvas canvas, Size size) {
    final Size(width: w, height: h) = size;
    Path slab(double out) {
      // Only the front one goes to the edges, or the others shine through there.
      final edge = out == 0 ? -6.0 : 4.0;
      return Path()..addPolygon(
        isNarrow
            ? [
                Offset(-6, h * 0.72 - out * 0.6),
                Offset(w + 6, h * 0.92 - out * 1.4),
                Offset(w + 6, h - edge),
                Offset(-6, h - edge),
              ]
            : [
                Offset(edge, 0),
                Offset(w * 0.4 + out * 1.9, 0),
                Offset(w * _bottom + out * 0.8, h),
                Offset(edge, h),
              ],
        true,
      );
    }

    final large = isNarrow ? 0.5 : 1.0;
    canvas
      ..drawPath(slab(20 * large), Paint()..color = const Color(0xFF14090A))
      ..drawPath(slab(16 * large), Paint()..color = edge)
      ..drawPath(slab(10 * large), Paint()..color = accent)
      ..drawPath(slab(0), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SlabPainter old) =>
      old.color != color ||
      old.accent != accent ||
      old.edge != edge ||
      old.isNarrow != isNarrow;
}

/// The artwork of a Leader, or a ship in its color.
class const LeaderPicture({
  /// The Leader, if the cards are known.
  required final CardDefinition? leader,

  /// Draws the artwork.
  required final LobbyArtBuilder? art,

  /// Which part of the artwork shows.
  final Alignment alignment = const Alignment(0, -0.8),
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final leader = this.leader;
    final color = leader?.colors.firstOrNull;
    final fallback = LobbyScenePicture(
      scene: .voyage,
      tint: color == null
          ? null
          : soloColorAccent(color, RealmStyle.of(context).brightness),
    );
    return leader == null
        ? fallback
        : art?.call(context, leader, fallback, alignment) ?? fallback;
  }
}

/// The Leader of a deck with its number and its colors.
class const LeaderLine({
  /// The deck.
  required final SavedDeckDto deck,

  /// The Leader of [deck], if the cards are known.
  required final CardDefinition? leader,

  /// What the game calls its parts.
  final GameWords words = const GameWords(),
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final leader = this.leader;
    final colors = [
      for (final color in CardColor.values)
        if (leader?.colors.contains(color) ?? false) color,
    ];
    return Text.rich(
      TextSpan(
        style: context.texts.small,
        children: [
          for (final color in colors)
            WidgetSpan(
              alignment: .middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SoloColorDot(color: color),
              ),
            ),
          TextSpan(
            text: leader == null
                ? '${words.leader} ${deck.leaderId}'
                : '${leader.nameWithId} • ${colors.map(soloColorLabel).join(' / ')}',
          ),
        ],
      ),
    );
  }
}

/// Playing against other people: a picture, and below it the [children].
class const OnlinePanel({
  /// Says for whom this is, or what is wrong.
  required final String hint,

  /// The controls, from the top to the bottom.
  required final List<Widget> children,

  /// Whether there is room for the picture.
  required final bool hasPicture,

  /// Whether nobody can be reached now, which the picture shows too.
  final bool isOffline = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return RealmCard(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (hasPicture)
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 120),
                child: LobbyScenePicture(
                  scene: .duel,
                  tint: isOffline ? colors.inkSoft : null,
                ),
              ),
            ),
          Padding(
            padding: .all(hasPicture ? 20 : 16),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                Row(
                  spacing: 10,
                  children: [
                    if (isOffline)
                      Icon(RealmIcons.cloudSlash, color: colors.inkSoft),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text('Online', style: texts.heading),
                      ),
                    ),
                  ],
                ),
                Text(hint, style: texts.small),
                const SizedBox(height: 2),
                ...children,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A picture of something to play, which opens it.
class const ModeTile({
  /// The identifier.
  required final String name,

  /// The picture.
  required final LobbyScene scene,

  /// A word or two.
  required final String label,

  /// What it is, in a sentence.
  required final String hint,

  /// Opens it.
  required final VoidCallback onOpen,

  /// The height of a picture above the text, or `null` for one beside it.
  required final double? pictureHeight,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final RealmStyle(:colors, :texts, :isInk) = style;
    final place = PanelPlace.of(context);
    final cut = InkCut.panel(
      pictureHeight == null ? 0 : 12,
      left: !place.isFirst,
      right: !place.isLast,
    );
    final text = Padding(
      padding: isInk
          ? .fromLTRB(pictureHeight == null ? 20 : 18, 10, 20, 14)
          : const .fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 2,
        children: [
          if (!isInk || pictureHeight == null)
            Text(label, style: texts.heading),
          Text(hint, style: texts.small),
        ],
      ),
    );
    return Semantics(
      identifier: name,
      child: RealmPressable.builder(
        onPressed: onOpen,
        builder: (context, states) {
          final isTouched =
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused);
          final picture = ClipRect(
            child: AnimatedScale(
              scale: isTouched ? 1.06 : 1,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: LobbyScenePicture(scene: scene),
            ),
          );
          // Not painted again in each frame while the page scrolls.
          return RepaintBoundary(
            child: Container(
              clipBehavior: .antiAlias,
              decoration: style.plate(
                .card,
                cut: cut,
                color: colors.surface,
                under: isTouched ? colors.splash : colors.ink,
                reach: isTouched ? 6 : 2,
              ),
              foregroundDecoration: isInk
                  ? null
                  : BoxDecoration(
                      borderRadius: Leaf.card,
                      border: Border.all(
                        color: isTouched ? colors.brand : colors.line,
                      ),
                    ),
              child: PressTint(
                states: states,
                child: switch (pictureHeight) {
                  final height? => Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      SizedBox(
                        height: height,
                        child: isInk
                            ? Stack(
                                fit: .expand,
                                clipBehavior: .none,
                                children: [
                                  // Up to the slanted side.
                                  Positioned(
                                    left: 0,
                                    top: 0,
                                    bottom: 0,
                                    right: place.isLast ? 0 : -12,
                                    child: picture,
                                  ),
                                  Positioned(
                                    left: 14,
                                    right: place.isLast ? 14 : 24,
                                    bottom: 8,
                                    child: Align(
                                      alignment: .bottomLeft,
                                      heightFactor: 1,
                                      // One line, however long the name is.
                                      child: FittedBox(
                                        fit: .scaleDown,
                                        child: InkTitle(child: Text(label)),
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : picture,
                      ),
                      text,
                    ],
                  ),
                  null => IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: .stretch,
                      children: [
                        SizedBox(width: 104, child: picture),
                        Expanded(
                          child: Align(alignment: .centerLeft, child: text),
                        ),
                      ],
                    ),
                  ),
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Where a panel is in its row, because the outer sides of a row are straight.
class const PanelPlace({
  /// Whether nothing is to the left of it.
  required final bool isFirst,

  /// Whether nothing is to the right of it.
  required final bool isLast,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The place of the panel around [context]. One alone fills its row.
  static ({bool isFirst, bool isLast}) of(BuildContext context) =>
      switch (context.dependOnInheritedWidgetOfExactType<PanelPlace>()) {
        final place? => (isFirst: place.isFirst, isLast: place.isLast),
        null => (isFirst: true, isLast: true),
      };

  @override
  bool updateShouldNotify(PanelPlace old) =>
      old.isFirst != isFirst || old.isLast != isLast;
}

/// [tiles] in rows that are all full, with as many in one as fit.
class const ModeTiles({
  /// From the most important one on.
  required final List<Widget> tiles,

  /// How many fit beside each other.
  required final int columns,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final rows = (tiles.length / columns).ceil();
    final perRow = rows == 0 ? 0 : (tiles.length / rows).ceil();
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        for (var at = 0; at < tiles.length; at += perRow)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                for (var i = at; i < tiles.length && i < at + perRow; i++)
                  Expanded(
                    child: PanelPlace(
                      isFirst: i == at,
                      isLast: i == tiles.length - 1 || i == at + perRow - 1,
                      child: tiles[i],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
