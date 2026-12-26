import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../labels.dart';
import '../theme/leaf.dart';
import '../theme/realm_theme.dart';

/// Opens [builder] in front of the page, mostly a [RealmDialog]. Returns what
/// the dialog closes with.
///
/// Turn [canDismiss] off where a tap next to the dialog could lose something.
Future<T?> showRealmDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool canDismiss = true,
}) => _show(
  context,
  builder: (context) => SafeArea(child: Center(child: builder(context))),
  canDismiss: canDismiss,
  from: const Offset(0, 0.03),
);

/// Opens [builder] over the whole page, such as a form that needs the room.
/// It stays above the keyboard. Put a `RealmTopBar` in it, whose title is what
/// screen readers say. It fills the whole screen with [color], which is mostly
/// that of the other pages.
Future<T?> showRealmPage<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? color,
}) => _show(
  context,
  builder: (context) => ColoredBox(
    color: color ?? context.colors.ground,
    child: Padding(
      padding: .only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: SafeArea(
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            child: SizedBox.expand(child: Builder(builder: builder)),
          ),
        ),
      ),
    ),
  ),
  canDismiss: false,
  from: const Offset(0, 0.03),
);

/// Opens [builder] as a sheet that comes up from the bottom of the screen, such
/// as for a choice that goes with what is behind it. Screen readers say [label]
/// when it opens.
///
/// It scrolls if it is too long. Turn [scrolls] off for content that does so
/// itself, such as a list above a button that always stays in sight.
Future<T?> showRealmSheet<T>({
  required BuildContext context,
  required String label,
  required WidgetBuilder builder,
  bool scrolls = true,
}) => _show(
  context,
  builder: (context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: .only(top: 40, bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: .bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: label,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.colors.raised,
                borderRadius: const .only(
                  topLeft: .circular(6),
                  topRight: .circular(32),
                ),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  child: scrolls
                      ? SingleChildScrollView(child: builder(context))
                      : builder(context),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
  canDismiss: true,
  from: const Offset(0, 0.3),
);

Future<T?> _show<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required bool canDismiss,
  required Offset from,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  // A dialog looks like the page that opens it, even where that has its own.
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push(
    RawDialogRoute<T>(
      barrierDismissible: canDismiss,
      barrierLabel: RealmLabels.of(context).dismiss,
      barrierColor: const Color(0x73081210),
      transitionDuration: const Duration(milliseconds: 180),
      traversalEdgeBehavior: .closedLoop,
      pageBuilder: (_, _, _) => themes.wrap(
        // Also for a dialog that opens from outside of any page.
        Builder(
          builder: (context) => DefaultTextStyle(
            style: context.texts.body,
            child: IconTheme(
              data: IconThemeData(color: context.colors.ink, size: 24),
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, _, child) {
        final rise = CurveTween(curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: animation.drive(rise),
          child: SlideTransition(
            position: animation.drive(
              Tween(
                begin: MediaQuery.disableAnimationsOf(context)
                    ? Offset.zero
                    : from,
                end: Offset.zero,
              ).chain(rise),
            ),
            child: child,
          ),
        );
      },
    ),
  );
}

/// A question or a small form in front of the page. Open it with
/// [showRealmDialog].
class RealmDialog extends StatelessWidget {
  /// Creates a dialog.
  const RealmDialog({
    required this.title,
    required this.content,
    required this.actions,
    super.key,
    this.maxWidth = 560,
    this.fillsWidth = false,
    this.edge = 24,
  });

  /// Mostly a [Text].
  final Widget title;

  /// Below the title. It scrolls if it is too long.
  final Widget content;

  /// The buttons, with the main one last.
  final List<Widget> actions;

  /// How wide the dialog can get.
  final double maxWidth;

  /// Whether the dialog is as wide as it can be, instead of as wide as its
  /// content. A [content] with a list or a [LayoutBuilder] in it needs this,
  /// because these cannot say how wide they are. The list also needs
  /// `shrinkWrap`.
  final bool fillsWidth;

  /// The room to the left and right of [title] and [content].
  final double edge;

  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final column = Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: .fromLTRB(edge, 24, edge, 8),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                Semantics(
                  header: true,
                  namesRoute: true,
                  container: true,
                  child: DefaultTextStyle(
                    style: style.texts.heading,
                    child: title,
                  ),
                ),
                content,
              ],
            ),
          ),
        ),
        Padding(
          padding: const .fromLTRB(12, 8, 20, 20),
          child: Wrap(
            alignment: .end,
            runSpacing: 8,
            // Not `spacing`, which a Wrap leaves out when it says how wide it is.
            children: [
              for (final action in actions)
                Padding(
                  padding: const .symmetric(horizontal: 4),
                  child: action,
                ),
            ],
          ),
        ),
      ],
    );
    return AnimatedPadding(
      duration: const Duration(milliseconds: 100),
      // Above the keyboard.
      padding:
          MediaQuery.viewInsetsOf(context) +
          const .symmetric(horizontal: 12, vertical: 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: 280, maxWidth: maxWidth),
        child: Semantics(
          role: SemanticsRole.alertDialog,
          scopesRoute: true,
          explicitChildNodes: true,
          child: Container(
            clipBehavior: .antiAlias,
            decoration: BoxDecoration(
              color: style.colors.raised,
              borderRadius: Leaf.sheet,
              border: Border.all(color: style.colors.line),
            ),
            child: fillsWidth
                ? SizedBox(width: maxWidth, child: column)
                : IntrinsicWidth(child: column),
          ),
        ),
      ),
    );
  }
}
