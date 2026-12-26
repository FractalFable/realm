import 'package:flutter/widgets.dart';

import '../labels.dart';
import '../theme/leaf.dart';
import '../theme/realm_theme.dart';
import 'button.dart';

/// The leaves at both ends of a text that is selected with a finger.
final leafSelectionControls = _LeafSelectionControls();

class _LeafSelectionControls extends TextSelectionControls
    with TextSelectionHandleControls {
  static const _size = 22.0;

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) => GestureDetector(
    behavior: .translucent,
    onTap: onTap,
    child: SizedBox.square(
      dimension: _size,
      child: Transform.rotate(
        // The tip points at the text.
        angle: switch (type) {
          .left => 1.5708,
          .right => 0,
          .collapsed => 0.7854,
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.brand,
            borderRadius: const .only(
              topRight: .circular(_size / 2),
              bottomLeft: .circular(_size / 2),
              bottomRight: .circular(_size / 2),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) =>
      switch (type) {
        .left => const Offset(_size, 0),
        .right => .zero,
        .collapsed => const Offset(_size / 2, -4),
      };

  @override
  Size getHandleSize(double textLineHeight) => const Size.square(_size);
}

/// Offers to copy, paste, and so on, above the text.
Widget buildLeafTextMenu(BuildContext context, EditableTextState text) =>
    LeafTextMenu(
      anchors: text.contextMenuAnchors,
      items: text.contextMenuButtonItems,
    );

/// A small bar with what people can do with the text that they selected.
class LeafTextMenu extends StatelessWidget {
  /// Creates the bar.
  const LeafTextMenu({required this.anchors, required this.items, super.key});

  /// Where the text is.
  final TextSelectionToolbarAnchors anchors;

  /// What people can do.
  final List<ContextMenuButtonItem> items;

  @override
  Widget build(BuildContext context) {
    final labels = RealmLabels.of(context);
    final colors = context.colors;
    final buttons = [
      for (final item in items)
        if (switch (item.type) {
              .cut => labels.cut,
              .copy => labels.copy,
              .paste => labels.paste,
              .selectAll => labels.selectAll,
              _ => item.label,
            }
            case final label?)
          RealmButton.quiet(onPressed: item.onPressed, child: Text(label)),
    ];
    if (buttons.isEmpty) {
      return const SizedBox.shrink();
    }
    final top = MediaQuery.paddingOf(context).top + 8;
    return Padding(
      padding: .fromLTRB(8, top, 8, 8),
      child: CustomSingleChildLayout(
        delegate: TextSelectionToolbarLayoutDelegate(
          anchorAbove: anchors.primaryAnchor - Offset(8, top + 8),
          anchorBelow:
              (anchors.secondaryAnchor ?? anchors.primaryAnchor) -
              Offset(8, top - 24),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.raised,
            borderRadius: Leaf.control,
            border: Border.all(color: colors.lineStrong),
          ),
          child: SingleChildScrollView(
            scrollDirection: .horizontal,
            child: Row(mainAxisSize: .min, children: buttons),
          ),
        ),
      ),
    );
  }
}

/// A text that people can select and copy, such as a key or a link.
class RealmSelectableText extends StatelessWidget {
  /// Creates the text.
  const RealmSelectableText(this.text, {super.key, this.style});

  /// What to show.
  final String text;

  /// How it looks, if not as the text around it.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => SelectableRegion(
    selectionControls: leafSelectionControls,
    contextMenuBuilder: (context, region) => LeafTextMenu(
      anchors: region.contextMenuAnchors,
      items: region.contextMenuButtonItems,
    ),
    child: Text(text, style: style),
  );
}
