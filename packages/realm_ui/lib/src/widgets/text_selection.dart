import 'package:flutter/rendering.dart';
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

/// Lets people select and copy the text in [child], also across several texts.
/// Each line of it stays a line in the copy.
///
/// Needs a mouse or a finger. Where a text must also be copied with only a
/// keyboard, add a button that copies it.
///
/// Reads across the whole area line by line, as on a page. Tiles or columns
/// with several lines each would mix, so put those into a
/// `SelectionContainer.disabled`.
///
/// Leaves out what is on a control. Put it inside a scroll view, not around
/// one, because a scroll view joins its lines.
class RealmSelectionArea extends StatefulWidget {
  /// Creates the area.
  const RealmSelectionArea({required this.child, super.key});

  /// What holds the text.
  final Widget child;

  @override
  State<RealmSelectionArea> createState() => _RealmSelectionAreaState();
}

class _RealmSelectionAreaState extends State<RealmSelectionArea> {
  final _lines = _LinesDelegate();

  // The Tab key goes from control to control, and this is none.
  final _focus = FocusNode(debugLabel: 'selection', skipTraversal: true);

  @override
  void dispose() {
    _lines.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectableRegion(
    focusNode: _focus,
    selectionControls: leafSelectionControls,
    contextMenuBuilder: _buildRegionMenu,
    child: SelectionContainer(delegate: _lines, child: widget.child),
  );
}

/// Copies texts below each other as lines, and those side by side with a space.
/// Flutter would join them all without anything in between.
///
/// Texts below each other stay lines also if something tall stands beside them
/// all: `Total`, then `12 cards` above `4 Leaders`, gives two lines.
class _LinesDelegate extends StaticSelectionContainerDelegate {
  /// Where [text] is, or `null` if it has no place now.
  static Rect? _place(Selectable text) {
    final boxes = text.boundingBoxes;
    if (boxes.isEmpty) {
      return null;
    }
    return MatrixUtils.transformRect(
      text.getTransformTo(null),
      boxes.reduce((all, box) => all.expandToInclude(box)),
    );
  }

  @override
  SelectedContent? getSelectedContent() {
    final copy = StringBuffer();
    Rect? last;
    for (final text in selectables) {
      final content = text.getSelectedContent();
      if (content == null || content.plainText.isEmpty) {
        continue;
      }
      final place = _place(text);
      if (copy.isNotEmpty) {
        // Next to each other if they share any height, whatever their sizes.
        final isBeside =
            last != null && place != null && place.top < last.bottom - 1;
        copy.write(isBeside ? ' ' : '\n');
      }
      copy.write(content.plainText);
      last = place;
    }
    return copy.isEmpty ? null : SelectedContent(plainText: copy.toString());
  }
}

Widget _buildRegionMenu(BuildContext context, SelectableRegionState region) =>
    LeafTextMenu(
      anchors: region.contextMenuAnchors,
      items: region.contextMenuButtonItems,
    );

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
    contextMenuBuilder: _buildRegionMenu,
    child: Text(text, style: style),
  );
}
