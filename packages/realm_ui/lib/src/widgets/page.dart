import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../labels.dart';
import '../theme/leaf.dart';
import '../theme/realm_theme.dart';
import 'button.dart';
import 'card.dart';
import 'pressable.dart';

/// A page: a bar on top, the content, and maybe a bar at the bottom. It stays
/// clear of the keyboard and of the edges of the device.
class RealmPage extends StatelessWidget {
  /// Creates a page.
  const RealmPage({
    required this.child,
    super.key,
    this.topBar,
    this.bottomBar,
  });

  /// Mostly a [RealmTopBar].
  final Widget? topBar;

  /// Mostly a [RealmNavBar].
  final Widget? bottomBar;

  /// The content. It gets all the room that is left.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    return ColoredBox(
      color: style.colors.ground,
      child: Padding(
        padding: .only(bottom: keyboard),
        child: MediaQuery(
          data: media.removeViewInsets(removeBottom: true),
          child: DefaultTextStyle(
            style: style.texts.body,
            child: IconTheme(
              data: IconThemeData(color: style.colors.ink, size: 24),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  ?topBar,
                  Expanded(
                    child: SafeArea(
                      top: topBar == null,
                      bottom: bottomBar == null,
                      // What the bars cover is not in the way below them.
                      child: Builder(
                        builder: (context) => MediaQuery.removePadding(
                          context: context,
                          removeTop: true,
                          removeBottom: true,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                  ?bottomBar,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar at the top of a page, with its title. On a page that was opened from
/// another one, it has a button to go back.
class RealmTopBar extends StatelessWidget {
  /// Creates a bar.
  const RealmTopBar({
    required this.title,
    super.key,
    this.leading,
    this.actions = const [],
    this.bottom,
    this.backKey,
  });

  /// Mostly a [Text].
  final Widget title;

  /// In front of the title, if not the button to go back.
  final Widget? leading;

  /// At the end, such as a [RealmIconButton].
  final List<Widget> actions;

  /// Below the title, in the same bar.
  final Widget? bottom;

  /// The key of the button to go back.
  final Key? backKey;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final isOpened = ModalRoute.canPopOf(context) ?? false;
    final leading =
        this.leading ?? (isOpened ? RealmBackButton(key: backKey) : null);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: style.colors.ground,
          border: Border(bottom: BorderSide(color: style.colors.line)),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: .only(
                    left: leading == null ? 16 : 4,
                    right: actions.isEmpty ? 16 : 4,
                  ),
                  child: Row(
                    spacing: 4,
                    children: [
                      ?leading,
                      Expanded(
                        child: Semantics(
                          header: true,
                          namesRoute: true,
                          container: true,
                          child: DefaultTextStyle(
                            style: style.texts.heading,
                            maxLines: 1,
                            overflow: .ellipsis,
                            child: title,
                          ),
                        ),
                      ),
                      ...actions,
                    ],
                  ),
                ),
              ),
              ?bottom,
            ],
          ),
        ),
      ),
    );
  }
}

/// Goes to the page before.
class RealmBackButton extends StatelessWidget {
  /// Creates the button.
  const RealmBackButton({super.key, this.onPressed}) : _closes = false;

  /// Creates a cross that does the same, for what lies on top of a page.
  const RealmBackButton.close({super.key, this.onPressed}) : _closes = true;

  /// What happens instead of only closing the page.
  final VoidCallback? onPressed;

  final bool _closes;

  @override
  Widget build(BuildContext context) {
    final labels = RealmLabels.of(context);
    return RealmIconButton(
      icon: Icon(_closes ? RealmIcons.close : RealmIcons.arrowLeft),
      tooltip: _closes ? labels.close : labels.back,
      onPressed: onPressed ?? () => Navigator.maybePop(context).ignore(),
    );
  }
}

/// A part of the app, in a [RealmNavBar] or a [RealmNavRail].
@immutable
class RealmDestination {
  /// Creates a part of the app.
  const RealmDestination({
    required this.icon,
    required this.label,
    this.key,
    this.identifier,
    this.selectedIcon,
  });

  /// Stands for the part, maybe with a badge.
  final Widget icon;

  /// Instead of [icon] while the part is open.
  final Widget? selectedIcon;

  /// The name of the part.
  final String label;

  /// The key of the control.
  final Key? key;

  /// How tests in a browser find the control.
  final String? identifier;
}

/// The parts of the app side by side at the bottom of a phone.
class RealmNavBar extends StatelessWidget {
  /// Creates the bar.
  const RealmNavBar({
    required this.destinations,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// The parts, at most five.
  final List<RealmDestination> destinations;

  /// Which one is open.
  final int selected;

  /// Gets the one that people pick.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.surface,
      border: Border(top: BorderSide(color: context.colors.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const .symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: .start,
          children: [
            for (final (index, destination) in destinations.indexed)
              Expanded(
                // Its own state, also when another one appears before it.
                key: ValueKey(destination.label),
                child: _NavItem(
                  destination: destination,
                  isSelected: index == selected,
                  onPressed: () => onSelected(index),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The parts of the app below each other at the side of a wide screen.
class RealmNavRail extends StatelessWidget {
  /// Creates the rail.
  const RealmNavRail({
    required this.destinations,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// The parts. The rail scrolls if there is no room for all.
  final List<RealmDestination> destinations;

  /// Which one is open.
  final int selected;

  /// Gets the one that people pick.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.surface,
    child: SafeArea(
      right: false,
      child: Row(
        mainAxisSize: .min,
        children: [
          SingleChildScrollView(
            padding: const .symmetric(vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 88, maxWidth: 140),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 4,
                  children: [
                    for (final (index, destination) in destinations.indexed)
                      _NavItem(
                        // Its own state, also when another one appears before it.
                        key: ValueKey(destination.label),
                        destination: destination,
                        isSelected: index == selected,
                        onPressed: () => onSelected(index),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const RealmDivider.vertical(),
        ],
      ),
    ),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.isSelected,
    required this.onPressed,
    super.key,
  });

  final RealmDestination destination;
  final bool isSelected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final color = isSelected ? colors.onBrandSoft : colors.inkSoft;
    return Semantics(
      identifier: destination.identifier,
      child: RealmPressable.builder(
        key: destination.key,
        onPressed: onPressed,
        selected: isSelected,
        builder: (context, states) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Column(
            mainAxisSize: .min,
            mainAxisAlignment: .center,
            spacing: 2,
            children: [
              PressTint(
                states: states,
                corners: Leaf.small,
                color: color,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 60,
                  height: 32,
                  alignment: .center,
                  decoration: BoxDecoration(
                    color: colors.brandSoft.withValues(
                      alpha: isSelected ? 1 : 0,
                    ),
                    borderRadius: Leaf.small,
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(color: color, size: 24),
                    child: isSelected
                        ? destination.selectedIcon ?? destination.icon
                        : destination.icon,
                  ),
                ),
              ),
              Padding(
                padding: const .symmetric(horizontal: 4),
                child: Text(
                  destination.label,
                  textAlign: .center,
                  maxLines: 1,
                  overflow: .ellipsis,
                  // Long words would not fit on a small phone.
                  textScaler: MediaQuery.textScalerOf(context)
                      .clamp(maxScaleFactor: 1.3),
                  style: texts.tiny.copyWith(
                    color: isSelected ? colors.ink : colors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
