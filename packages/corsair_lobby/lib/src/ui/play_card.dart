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

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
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
          child: DecoratedBox(decoration: BoxDecoration(gradient: fade)),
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
                    style: isNarrow ? texts.title : texts.display,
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
        color: base,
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
                        widthFactor: 0.64,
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
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final text = Padding(
      padding: const .fromLTRB(16, 12, 16, 14),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 2,
        children: [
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
          return Container(
            clipBehavior: .antiAlias,
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: Leaf.card,
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: Leaf.card,
              border: Border.all(color: isTouched ? colors.brand : colors.line),
            ),
            child: PressTint(
              states: states,
              child: switch (pictureHeight) {
                final height? => Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    SizedBox(height: height, child: picture),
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
          );
        },
      ),
    );
  }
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
                for (final tile in tiles.skip(at).take(perRow))
                  Expanded(child: tile),
              ],
            ),
          ),
      ],
    );
  }
}
