import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'lobby_scenes.dart';

/// A part of the lobby below a drawn picture.
class const LobbyPanel({
  /// The picture.
  required final LobbyScene scene,

  /// A word or two.
  required final String title,

  /// From the top to the bottom.
  required final List<Widget> children,

  /// What belongs to the title, such as a button or how many there are.
  final Widget? trailing,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return RealmCard(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          SizedBox(
            height: 112,
            child: Stack(
              fit: .expand,
              clipBehavior: .none,
              children: [
                LobbyScenePicture(scene: scene),
                Positioned(
                  left: -1,
                  right: -1,
                  bottom: -1,
                  height: 48,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: .bottomCenter,
                        end: .topCenter,
                        colors: [
                          colors.surface,
                          colors.surface.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const .fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 12,
              children: [
                Wrap(
                  alignment: .spaceBetween,
                  crossAxisAlignment: .center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: texts.heading),
                    ),
                    ?trailing,
                  ],
                ),
                ...children,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A part of the lobby with nothing in it yet: only [text], beside a small
/// picture.
class const EmptyLobbyPanel({
  /// The picture.
  required final LobbyScene scene,

  /// A word or two.
  required final String title,

  /// Says that there is nothing, or what to do about it.
  required final Widget text,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmCard(
    child: Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 104,
          child: LobbyScenePicture(scene: scene),
        ),
        Padding(
          padding: const .fromLTRB(120, 16, 16, 16),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 4,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: context.texts.heading),
              ),
              text,
            ],
          ),
        ),
      ],
    ),
  );
}

/// One room, match, or player in a [LobbyPanel].
class const LobbyRow({
  /// What is in the row.
  required final Widget child,

  /// Whether this is the first of all.
  final bool isMarked = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Color.lerp(colors.surface, colors.sunken, 0.5),
        borderRadius: Leaf.control,
        border: isMarked ? Border.all(color: colors.brand) : null,
      ),
      child: Padding(padding: const .all(12), child: child),
    );
  }
}

/// The first letter of a player's [handle], always in the same color.
class const PlayerBadge({
  /// The name of the player.
  required final String handle,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final looks = [
      (colors.brandSoft, colors.onBrandSoft),
      (colors.leafSoft, colors.onLeafSoft),
      (colors.emberSoft, colors.onEmberSoft),
    ];
    final sum = handle.codeUnits.fold(
      7,
      (sum, unit) => (sum * 31 + unit) % 9973,
    );
    final (background, foreground) = looks[sum % looks.length];
    final name = handle.trim();
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 36,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: Leaf.small,
          ),
          child: Center(
            child: Text(
              name.isEmpty
                  ? '?'
                  : String.fromCharCode(name.runes.first).toUpperCase(),
              textScaler: .noScaling,
              style: texts.name.copyWith(color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two players against each other, with their badges and [details] below.
class const PlayersLine({
  /// The player on the first seat.
  required final String p1,

  /// The player on the second seat.
  required final String p2,

  /// What else there is to say.
  required final Widget details,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      Row(
        mainAxisSize: .min,
        spacing: 4,
        children: [
          PlayerBadge(handle: p1),
          PlayerBadge(handle: p2),
        ],
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: .start,
          spacing: 4,
          children: [
            Text(
              '$p1 vs $p2',
              style: context.texts.name,
              maxLines: 2,
              overflow: .ellipsis,
            ),
            details,
          ],
        ),
      ),
    ],
  );
}

/// [info], and the [action] beside it, or below it where there is little room.
class const InfoWithAction({
  /// What this is about.
  required final Widget info,

  /// Mostly a button.
  required final Widget action,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        constraints.maxWidth < MediaQuery.textScalerOf(context).scale(420)
        ? Column(
            crossAxisAlignment: .stretch,
            spacing: 10,
            children: [
              info,
              Align(alignment: .centerStart, child: action),
            ],
          )
        : Row(
            spacing: 12,
            children: [
              Expanded(child: info),
              action,
            ],
          ),
  );
}
