/// Checks for the widget tests of every package that shows something.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'src/widgets/pressable.dart';

/// Names each control on the page or dialog on top that people cannot fully
/// touch, even after scrolling to it: it is cut off, or something covers it.
///
/// Scrolls to one control after the other, so call it at the end of a test, and
/// once per screen size. [pump] is `tester.pumpAndSettle`. A lazy list is only
/// checked as far as it is built, and a control that is off does not count.
///
/// ```dart
/// expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
/// ```
Future<List<String>> controlsOutOfReach(Future<void> Function() pump) async {
  final controls = <Element>[];
  void collect(Element element) {
    if (element.widget case RealmPressable(:final onPressed, :final onLongPress)
        when onPressed != null || onLongPress != null) {
      controls.add(element);
    }
    element.debugVisitOnstageChildren(collect);
  }

  WidgetsBinding.instance.rootElement!.debugVisitOnstageChildren(collect);

  final missed = <String>[];
  for (final control in controls) {
    // Scrolling can remove a row, and a dialog blocks the page below it.
    if (!control.mounted || !(ModalRoute.isCurrentOf(control) ?? true)) {
      continue;
    }
    final name = _nameOf(control);
    var missing = _spots.toSet();
    // One that is larger than the screen comes into sight part by part.
    for (final alignment in const [0.5, 0.0, 1.0]) {
      if (missing.isEmpty || !control.mounted) {
        break;
      }
      await Scrollable.ensureVisible(control, alignment: alignment);
      await pump();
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
