import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme/leaf.dart';
import '../theme/realm_theme.dart';

/// Shows short messages near the bottom of the screen, such as "Saved". They
/// go away by themselves, so never say anything there that people need.
///
/// Get it before an `await`, because the page may be gone afterwards.
class RealmToasts {
  RealmToasts._(this._overlay, this._style);

  /// The messages of the app around [context].
  factory RealmToasts.of(BuildContext context) =>
      RealmToasts._(Overlay.of(context, rootOverlay: true), .of(context));

  static final _shown = Expando<OverlayEntry>();

  final OverlayState _overlay;
  final RealmStyle _style;

  /// Shows [message] instead of the one that is there.
  void show(String message) {
    if (!_overlay.mounted) {
      return;
    }
    clear();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) =>
          _Toast(message: message, style: _style, onDone: () => _remove(entry)),
    );
    _shown[_overlay] = entry;
    _overlay.insert(entry);
  }

  /// Takes the message away.
  void clear() {
    if (_shown[_overlay] case final entry?) {
      _remove(entry);
    }
  }

  void _remove(OverlayEntry entry) {
    if (identical(_shown[_overlay], entry)) {
      _shown[_overlay] = null;
      entry
        ..remove()
        ..dispose();
    }
  }
}

class _Toast extends StatefulWidget {
  const _Toast({
    required this.message,
    required this.style,
    required this.onDone,
  });

  final String message;
  final RealmStyle style;
  final VoidCallback onDone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _controller.forward().ignore();
    // Longer for a long text.
    _timer = Timer(
      Duration(milliseconds: 4000 + 40 * widget.message.length),
      () => unawaited(_leave()),
    );
  }

  Future<void> _leave() async {
    await _controller.reverse();
    if (mounted) {
      widget.onDone();
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = widget.style;
    final isNarrow = MediaQuery.sizeOf(context).width < 600;
    return Positioned(
      left: 16,
      right: 16,
      // Above the bar at the bottom of a phone, and above the keyboard.
      bottom:
          MediaQuery.viewInsetsOf(context).bottom +
          MediaQuery.viewPaddingOf(context).bottom +
          (isNarrow ? 88 : 24),
      child: IgnorePointer(
        child: FadeTransition(
          opacity: _controller,
          child: Align(
            alignment: .bottomCenter,
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Container(
                key: const ValueKey('realm_toast'), // For tests.
                constraints: const BoxConstraints(maxWidth: 560),
                padding: const .symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  color: colors.night,
                  borderRadius: Leaf.control,
                ),
                child: Text(
                  widget.message,
                  style: texts.body.copyWith(color: colors.onNight),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
