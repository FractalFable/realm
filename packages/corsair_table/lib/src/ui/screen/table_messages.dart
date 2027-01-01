import 'dart:async';

import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../replay_flags.dart';
import '../table_effects.dart';

/// What a flag of the replay says about the step that is shown.
String? flagNoteOn(TableActive active) => active.mode == .replay
    ? active.replayFlags.noteAt(
        active.replayStep ?? 0,
        isPlaying: active.replayPlaying,
      )
    : null;

/// The [flagNoteOn] on a table that has its errors in the column beside it.
Widget? flagNoteOnTable(TableActive active) => switch (flagNoteOn(active)) {
  final note? => Positioned.fill(
    child: AboveTableEffects(
      child: Align(
        alignment: .topCenter,
        child: Padding(
          padding: const .all(8),
          child: ReplayFlagNote(note: note),
        ),
      ),
    ),
  ),
  null => null,
};

/// What the player has to know, on top of the boards, where it moves nothing.
/// The page beside a wide table has its own place for it.
class const TableNotes({
  required final TableActive active,

  /// Whether the error is at the top, too, and not between the boards.
  required final bool isAtTop,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const .all(8),
    child: Stack(
      children: [
        Align(
          alignment: isAtTop ? .topCenter : .center,
          child: Padding(
            // The power is at the top of the cards below, and stays free.
            padding: .only(bottom: isAtTop ? 0 : 36),
            child: switch (active.errorBanner) {
              final message? => _ErrorNote(
                // A new one has all of its time, and comes in again.
                key: ValueKey((active.errorCount, message)),
                message: message,
                count: active.errorCount,
                isBrief: active.isErrorBrief,
                onDismiss: context.read<TableCubit>().clearErrorBanner,
              ),
              null => switch (flagNoteOn(active)) {
                final note? => ReplayFlagNote(note: note),
                null => null,
              },
            },
          ),
        ),
        // The error is more important where both are in one place.
        if (active.reconnecting && !(isAtTop && active.errorBanner != null))
          Align(
            alignment: .topCenter,
            child: IgnorePointer(
              child: InkTheme(
                builder: (ink) => InkPlate(
                  key: const ValueKey('corsair_reconnecting_banner'),
                  accent: InkColors.yellow,
                  child: Row(
                    mainAxisSize: .min,
                    spacing: 8,
                    children: [
                      const SizedBox.square(
                        dimension: 14,
                        child: RealmSpinner(color: InkColors.white),
                      ),
                      Flexible(
                        child: Text('Reconnecting…', style: ink.texts.small),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Why something did not work. A tap anywhere on it takes it away.
class const _ErrorNote({
  required final String message,
  required final int count,
  required final bool isBrief,
  required final VoidCallback onDismiss,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => _GoesAway(
    message: isBrief ? message : null,
    count: count,
    onGone: onDismiss,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? .zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      builder: (_, value, child) => Opacity(
        opacity: value.clamp(0, 1),
        child: Transform.scale(scale: 0.9 + 0.1 * value, child: child),
      ),
      child: GestureDetector(
        behavior: .opaque,
        excludeFromSemantics: true,
        onTap: onDismiss,
        child: InkTheme(
          builder: (ink) => InkPlate(
            key: const ValueKey('corsair_error_banner'),
            accent: InkColors.coral,
            padding: const .only(left: 14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Row(
                mainAxisSize: .min,
                spacing: 8,
                children: [
                  const Icon(
                    RealmIcons.warning,
                    size: 20,
                    color: InkColors.coral,
                  ),
                  Flexible(
                    child: ConstrainedBox(
                      // A longer one scrolls.
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height / 4,
                      ),
                      child: SingleChildScrollView(
                        padding: const .symmetric(vertical: 6),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            message,
                            style: ink.texts.small.copyWith(
                              color: InkColors.white,
                              fontWeight: .w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  RealmIconButton(
                    key: const ValueKey('corsair_dismiss_error'),
                    tooltip: 'Dismiss error',
                    icon: const Icon(
                      RealmIcons.close,
                      size: 18,
                      color: InkColors.white,
                    ),
                    onPressed: onDismiss,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Calls [onGone] once there was time to read [message]. It stays without one,
/// and for people who use a screen reader or a similar aid.
class const _GoesAway({
  required final String? message,

  /// See [TableActive.errorCount].
  required final int count,
  required final VoidCallback onGone,
  required final Widget child,
}) extends StatefulWidget {
  @override
  State<_GoesAway> createState() => _GoesAwayState();
}

class _GoesAwayState extends State<_GoesAway> {
  Timer? _timer;
  bool? _staysForAid;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final stays = MediaQuery.accessibleNavigationOf(context);
    if (stays == _staysForAid) return;
    _staysForAid = stays;
    _start();
  }

  @override
  void didUpdateWidget(covariant _GoesAway oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.message != oldWidget.message ||
        widget.count != oldWidget.count) {
      _start();
    }
  }

  void _start() {
    _timer?.cancel();
    final message = widget.message;
    if (message == null || _staysForAid!) return;
    // As long as a toast.
    _timer = Timer(
      Duration(milliseconds: 4000 + 40 * message.length),
      () => widget.onGone(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class ReconnectingBanner extends StatelessWidget {
  const ReconnectingBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = colors.onLeafSoft;
    return ColoredBox(
      key: const ValueKey('corsair_reconnecting_banner'),
      color: colors.leafSoft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          spacing: 8,
          children: [
            SizedBox.square(dimension: 14, child: RealmSpinner(color: fg)),
            Flexible(
              child: Text(
                'Reconnecting…',
                style: context.texts.small.copyWith(
                  color: fg,
                  fontWeight: .w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ErrorBanner extends StatelessWidget {
  const ErrorBanner({
    required this.message,
    required this.onDismiss,
    required this.isBrief,
    required this.count,
    required this.maxLines,
    super.key,
  });

  final String message;

  /// Cuts a long message off where the other controls need the room.
  final int maxLines;

  /// See [TableActive.isErrorBrief].
  final bool isBrief;

  /// See [TableActive.errorCount].
  final int count;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _GoesAway(
      message: isBrief ? message : null,
      count: count,
      onGone: onDismiss,
      child: ColoredBox(
        key: const ValueKey('corsair_error_banner'),
        color: colors.dangerSoft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Icon(RealmIcons.warning, color: colors.onDangerSoft),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  child: Text(
                    message,
                    maxLines: maxLines,
                    overflow: .ellipsis,
                    style: context.texts.small.copyWith(
                      color: colors.onDangerSoft,
                    ),
                  ),
                ),
              ),
              RealmIconButton(
                key: const ValueKey('corsair_dismiss_error'),
                tooltip: 'Dismiss error',
                icon: Icon(RealmIcons.close, color: colors.onDangerSoft),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HeaderBadge extends StatelessWidget {
  const HeaderBadge({
    required this.label,
    required this.background,
    required this.foreground,
    super.key,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(
        label,
        style: context.texts.small.copyWith(
          color: foreground,
          fontWeight: .w600,
        ),
      ),
    ),
  );
}

/// Counts down to [deadlineMs], and builds itself again each second.
class DeadlineClock extends StatefulWidget {
  const DeadlineClock({
    required this.deadlineMs,
    required this.builder,
    this.nowMs,
    super.key,
  });

  final int deadlineMs;
  final int Function()? nowMs;
  final Widget Function(BuildContext context, int seconds) builder;

  @override
  State<DeadlineClock> createState() => _CountdownState();
}

class _CountdownState extends State<DeadlineClock> {
  Timer? _timer;
  late int _remaining;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant DeadlineClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deadlineMs != widget.deadlineMs ||
        oldWidget.nowMs != widget.nowMs) {
      _sync();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sync() {
    _timer?.cancel();
    _remaining = _compute();
    if (_remaining <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final next = _compute();
      if (next != _remaining && mounted) setState(() => _remaining = next);
      if (next <= 0) {
        _timer?.cancel();
        _timer = null;
      }
    });
  }

  int _compute() {
    final now = widget.nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;
    final diffMs = widget.deadlineMs - now;
    return diffMs <= 0 ? 0 : (diffMs / 1000).ceil().clamp(0, 9999);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _remaining);
}
