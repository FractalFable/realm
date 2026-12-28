import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A [body] that scrolls itself and takes the room between a [header] and a
/// [footer], which always stay in sight.
///
/// On a sideways phone, large text or the keyboard may leave no room between
/// them. Then the body keeps [minBodyHeight], and all of this scrolls, so that
/// no button is cut off.
///
/// It cannot be in an [IntrinsicWidth]. In a page that scrolls already, the body
/// is as high as it needs to be.
class RealmBarsAndBody extends StatelessWidget {
  /// Creates the parts below each other.
  const RealmBarsAndBody({
    required this.body,
    super.key,
    this.header,
    this.footer,
    this.minBodyHeight = 160,
    this.fillsHeight = true,
  });

  /// Above the body.
  final Widget? header;

  /// Mostly a list.
  final Widget body;

  /// Below the body, such as the main button.
  final Widget? footer;

  /// How high the body stays, at most half of the height that there is. Else
  /// it could fill the screen, and nobody could reach what is around it.
  final double minBodyHeight;

  /// Whether the body gets all the room that is left, also if it needs less.
  final bool fillsHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      primary: false,
      child: _Parts(
        header: header,
        body: body,
        footer: footer,
        height: constraints.maxHeight,
        minBodyHeight: math.min(minBodyHeight, constraints.maxHeight / 2),
        fillsHeight: fillsHeight,
      ),
    ),
  );
}

enum _Part { header, body, footer }

class _Parts extends SlottedMultiChildRenderObjectWidget<_Part, RenderBox> {
  const _Parts({
    required this.header,
    required this.body,
    required this.footer,
    required this.height,
    required this.minBodyHeight,
    required this.fillsHeight,
  });

  final Widget? header;
  final Widget body;
  final Widget? footer;
  final double height;
  final double minBodyHeight;
  final bool fillsHeight;

  @override
  Iterable<_Part> get slots => _Part.values;

  @override
  Widget? childForSlot(_Part slot) => switch (slot) {
    .header => header,
    .body => body,
    .footer => footer,
  };

  @override
  _RenderParts createRenderObject(BuildContext context) =>
      _RenderParts(height, minBodyHeight, fillsHeight: fillsHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderParts renderObject) =>
      renderObject.update(height, minBodyHeight, fillsHeight: fillsHeight);
}

class _RenderParts extends RenderBox
    with SlottedContainerRenderObjectMixin<_Part, RenderBox> {
  _RenderParts(this._height, this._minBody, {required bool fillsHeight})
    : _fills = fillsHeight;

  double _height;
  double _minBody;
  bool _fills;

  void update(double height, double minBody, {required bool fillsHeight}) {
    if (height != _height || minBody != _minBody || fillsHeight != _fills) {
      _height = height;
      _minBody = minBody;
      _fills = fillsHeight;
      markNeedsLayout();
    }
  }

  @override
  Iterable<RenderBox> get children => [
    for (final part in _Part.values) ?childForSlot(part),
  ];

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final bar = BoxConstraints.tightFor(width: width);
    final header = childForSlot(_Part.header)
      ?..layout(bar, parentUsesSize: true);
    final footer = childForSlot(_Part.footer)
      ?..layout(bar, parentUsesSize: true);
    final above = header?.size.height ?? 0;
    final room = math.max(
      _minBody,
      _height - above - (footer?.size.height ?? 0),
    );
    final body = childForSlot(_Part.body)!
      ..layout(
        BoxConstraints(
          minWidth: width,
          maxWidth: width,
          minHeight: _fills && room.isFinite ? room : 0,
          maxHeight: room,
        ),
        parentUsesSize: true,
      );
    final below = above + body.size.height;
    (body.parentData! as BoxParentData).offset = Offset(0, above);
    if (footer != null) {
      (footer.parentData! as BoxParentData).offset = Offset(0, below);
    }
    size = constraints.constrain(
      Size(width, below + (footer?.size.height ?? 0)),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      final at = (child.parentData! as BoxParentData).offset;
      context.paintChild(child, at + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children) {
      final isHit = result.addWithPaintOffset(
        offset: (child.parentData! as BoxParentData).offset,
        position: position,
        hitTest: (result, at) => child.hitTest(result, position: at),
      );
      if (isHit) {
        return true;
      }
    }
    return false;
  }
}
