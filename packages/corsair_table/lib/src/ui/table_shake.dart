import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// How far something heavy has moved the table.
class TableShake extends ValueNotifier<Offset> {
  TableShake() : super(.zero);

  /// What moves it now.
  Object? _by;
  bool _isDisposed = false;

  /// Lets [by] move the table to [offset] from its place.
  void move(Object by, Offset offset) {
    if (_isDisposed) return;
    _by = by;
    value = offset;
  }

  /// Puts the table back after this frame, because the tree is taken down now.
  void stopSoon(Object by) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_isDisposed && _by == by) value = .zero;
  });

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

/// Moves [child] a little when something heavy hits the table.
class const ShakenTable({
  required final ValueListenable<Offset> shake,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: shake,
    builder: (context, by, child) =>
        Transform.translate(offset: by, transformHitTests: false, child: child),
    child: RepaintBoundary(child: child),
  );
}
