/// Checks for the widget tests of every package that shows something.
library;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'src/theme/realm_texts.dart';
import 'src/widgets/pressable.dart';
import 'src/widgets/slider.dart';
import 'src/widgets/text_field.dart';

/// Loads the letters of the apps, for `setUpAll`. Those of tests are about twice
/// as wide, so they cannot say what fits.
Future<void> loadRealmFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
  final shout = FontLoader(RealmTexts.shout)
    ..addFont(rootBundle.load('packages/realm_ui/fonts/RealmInk-Regular.ttf'));
  await shout.load();
}

/// Names each control on the page or dialog on top that people cannot fully
/// touch, even after scrolling to it: it is cut off, or something covers it.
///
/// Controls are each [RealmPressable], [RealmTextField], and [RealmSlider] that
/// is on. A bare [GestureDetector] is not checked, nor is a row of a lazy list
/// that is not built at the start, or no longer once it is its turn.
///
/// Scrolls to one control after the other, so call it at the end of a test, and
/// once per screen size. [pump] is `tester.pumpAndSettle`.
///
/// ```dart
/// expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
/// ```
Future<List<String>> controlsOutOfReach(Future<void> Function() pump) async {
  final controls = <(String, Element)>[];
  final starts = <(ScrollableState, double)>[];
  void collect(Element element) {
    switch (element.widget) {
      case RealmTextField(enabled: true):
        // Its label and border are around the part that takes the taps.
        controls.add((_nameOf(element), _inputOf(element)));
      case Scrollable():
        final state = (element as StatefulElement).state as ScrollableState;
        starts.add((state, state.position.pixels));
      case RealmSlider(onChanged: != null):
      case RealmPressable(onPressed: != null):
      case RealmPressable(onLongPress: != null):
        controls.add((_nameOf(element), element));
      default:
    }
    element.debugVisitOnstageChildren(collect);
  }

  WidgetsBinding.instance.rootElement!.debugVisitOnstageChildren(collect);

  final missed = <String>[];
  for (final (name, control) in controls) {
    // Each from the start: a header may be gone after a scroll to what is below.
    for (final (scrollable, start) in starts) {
      if (scrollable.mounted) {
        scrollable.position.jumpTo(start);
      }
    }
    await pump();
    // Scrolling can remove a row, and a dialog blocks the page below it.
    if (!control.mounted || !_isOnTop(control)) {
      continue;
    }
    var missing = _spots.toSet().difference(_spotsInReach(control));
    // One that is larger than the screen comes into sight part by part.
    for (final alignment in const [0.5, 0.0, 1.0]) {
      if (missing.isEmpty || !control.mounted) {
        break;
      }
      await _scrollTo(control, alignment, pump);
      if (control.mounted) {
        missing = missing.difference(_spotsInReach(control));
      }
    }
    if (control.mounted && missing.isNotEmpty) {
      missed.add(name);
    }
  }
  return missed;
}

/// Whether no page or dialog is above [control], also none that covers a whole
/// navigator with it.
bool _isOnTop(Element control) {
  BuildContext? context = control;
  while (context != null) {
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      return false;
    }
    context = route?.navigator?.context;
  }
  return true;
}

Element _inputOf(Element field) {
  Element? input;
  void find(Element element) {
    if (element.widget is EditableText) {
      input = element;
    } else {
      element.visitChildren(find);
    }
  }

  find(field);
  return input!;
}

/// Like [Scrollable.ensureVisible], but only where a finger can scroll, too.
Future<void> _scrollTo(
  Element control,
  double alignment,
  Future<void> Function() pump,
) async {
  final target = control.renderObject!;
  // Each scroll view moves what is right in it, such as a list with the control.
  final moves = <(ScrollPosition, RenderObject)>[];
  var inside = target;
  var scrollable = Scrollable.maybeOf(control);
  while (scrollable != null) {
    moves.add((scrollable.position, inside));
    inside = scrollable.context.findRenderObject()!;
    scrollable = Scrollable.maybeOf(scrollable.context);
  }
  for (final (position, inside) in moves) {
    if (position.physics.shouldAcceptUserOffset(position)) {
      // Not `ensureVisible`, which misses the end of a control that is larger
      // than the list around it.
      final part = MatrixUtils.transformRect(
        target.getTransformTo(inside),
        target.paintBounds,
      ).intersect(inside.paintBounds);
      position.jumpTo(
        RenderAbstractViewport.of(inside)
            .getOffsetToReveal(inside, alignment, rect: part)
            .offset
            .clamp(position.minScrollExtent, position.maxScrollExtent),
      );
      // What is around it needs to know where the control is now.
      await pump();
      if (!control.mounted) {
        return;
      }
    }
  }
}

/// The middle of a control and of each of its sides.
const _spots = <Alignment>[
  .center,
  .centerLeft,
  .centerRight,
  .topCenter,
  .bottomCenter,
];

/// Those of [_spots] where a finger touches [control] now.
Set<Alignment> _spotsInReach(Element control) {
  final box = control.renderObject! as RenderBox;
  final area = (Offset.zero & box.size).deflate(
    box.size.shortestSide < 4 ? 0 : 2,
  );
  return _spots.where((spot) {
    final hits = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      hits,
      box.localToGlobal(spot.withinRect(area)),
      View.of(control).viewId,
    );
    return hits.path.any((entry) => entry.target == box);
  }).toSet();
}

/// The key of [control] or of what is around it, or else its first text.
String _nameOf(Element control) {
  String? name;
  bool isNamed(Element element) {
    if (element.widget.key case ValueKey<String>(:final value)) {
      name = value;
    }
    return name != null;
  }

  if (!isNamed(control)) {
    var steps = 0;
    // Farther away is the key of a whole panel.
    control.visitAncestorElements(
      (element) => !isNamed(element) && ++steps < 8,
    );
  }
  void findText(Element element) {
    if (element.widget case Text(:final data?)) {
      name ??= data;
    }
    element.visitChildren(findText);
  }

  findText(control);
  return name ?? '${control.widget}';
}
