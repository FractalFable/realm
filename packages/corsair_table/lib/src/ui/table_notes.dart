part of 'game_table_screen.dart';

/// What a flag of the replay says about the step that is shown.
String? _flagNote(TableActive active) => active.mode == .replay
    ? active.replayFlags.noteAt(
        active.replayStep ?? 0,
        isPlaying: active.replayPlaying,
      )
    : null;

/// The [_flagNote] on a table that has its errors in the column beside it.
Widget? _flagNoteOnTable(TableActive active) => switch (_flagNote(active)) {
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
class const _TableNotes({
  required final TableActive active,

  /// Whether the error is at the top, too, and not between the boards.
  required final bool isAtTop,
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
              null => switch (_flagNote(active)) {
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
