import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Gets new versions of the app onto this device while it is open. They count
/// from its next start on, and so do new cards of the server.
abstract class AppUpdates extends ChangeNotifier {
  /// Gets other cards than the app was opened with. Returns whether there are
  /// any.
  Future<bool> Function()? getCards;

  /// Whether something new only waits for the app to start again. A new version
  /// is then complete on this device.
  bool get isReady => _isReady;
  bool _isReady = false;

  Future<void>? _checking;

  /// Asks the server for something new, and gets it. Never fails: without a
  /// connection, there is nothing.
  Future<void> check() => _isReady
      ? Future.value()
      : _checking ??= _check().whenComplete(() => _checking = null);

  Future<void> _check() async {
    var isNew = false;
    try {
      isNew = await fetch();
    } on Object {
      // The next check tries again.
    }
    // After the version, which new cards can need.
    isNew = isNew || (await getCards?.call() ?? false);
    if (isNew && !_isDisposed) {
      _isReady = true;
      notifyListeners();
    }
  }

  /// Gets the new version, if there is one. Returns whether it is complete.
  @protected
  Future<bool> fetch();

  /// Whether the app may [restart] without a question while nobody uses it.
  bool get mayRestartUnasked => true;

  /// Saves the app for Windows on this computer, or `null` where the server has
  /// none or there is no use for it. This is known after the first [check].
  void Function()? get saveWindowsApp => null;

  /// Starts the app again, with the new version.
  Future<void> restart();

  bool _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

/// Gives [updates] to the app in [child].
class const AppUpdatesScope({
  /// `null` where the app cannot update itself.
  required final AppUpdates? updates,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The updates of the app, or `null` if it has none.
  static AppUpdates? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppUpdatesScope>()?.updates;

  @override
  bool updateShouldNotify(AppUpdatesScope oldWidget) =>
      updates != oldWidget.updates;
}

/// Looks for new versions as long as it is there: at the start, whenever the
/// player comes back to the app, and every [interval].
///
/// The app starts again by itself only if nobody has touched it since it was
/// opened or came back, no text field has anything in it, and [mayRestart] and
/// [AppUpdates.mayRestartUnasked] agree. Otherwise [UpdateNotice] offers it.
class const UpdateWatch({
  /// Whether nothing would be lost, and nobody would be disturbed.
  required final bool Function() mayRestart,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  /// How often an open app asks.
  static const interval = Duration(minutes: 5);

  @override
  State<UpdateWatch> createState() => _UpdateWatchState();
}

class _UpdateWatchState extends State<UpdateWatch> {
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  AppUpdates? _updates;
  bool _isTouched = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _onShow);
    HardwareKeyboard.instance.addHandler(_onKey);
    _startTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final updates = AppUpdatesScope.maybeOf(context);
    if (updates == _updates) return;
    _updates?.removeListener(_onReady);
    _updates = updates?..addListener(_onReady);
    unawaited(updates?.check());
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      UpdateWatch.interval,
      (_) => unawaited(_updates?.check()),
    );
  }

  void _onHide() => _timer?.cancel();

  void _onShow() {
    _isTouched = false;
    _startTimer();
    _onReady();
    unawaited(_updates?.check());
  }

  void _onReady() {
    final updates = _updates;
    if (updates != null &&
        updates.isReady &&
        updates.mayRestartUnasked &&
        !_isTouched &&
        !_hasText() &&
        widget.mayRestart()) {
      unawaited(updates.restart());
    }
  }

  /// Whether a text field has something in it, which a new start would lose.
  bool _hasText() {
    var isFound = false;
    void visit(Element element) {
      if (isFound) return;
      isFound = switch (element.widget) {
        EditableText(:final controller) => controller.text.isNotEmpty,
        _ => false,
      };
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return isFound;
  }

  bool _onKey(KeyEvent event) {
    _isTouched = true;
    return false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _updates?.removeListener(_onReady);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: .translucent,
    onPointerDown: (_) => _isTouched = true,
    onPointerSignal: (_) => _isTouched = true,
    child: widget.child,
  );
}

/// Offers to start the app again once a new version is there. Until then, it
/// takes no room.
class const UpdateNotice({
  /// Asks about what would be lost. Returns whether to go on.
  required final Future<bool> Function(BuildContext context) confirm,
  super.key,
}) extends StatelessWidget {
  Future<void> _restart(BuildContext context, AppUpdates updates) async {
    if (await confirm(context)) {
      await updates.restart();
    }
  }

  @override
  Widget build(BuildContext context) {
    final updates = AppUpdatesScope.maybeOf(context);
    if (updates == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        if (!updates.isReady) return const SizedBox.shrink();
        final RealmStyle(:colors, :texts) = RealmStyle.of(context);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Semantics(
            liveRegion: true,
            child: DecoratedBox(
              key: const ValueKey('corsair_update_notice'),
              decoration: RealmStyle.of(context)
                  .plate(.card, color: colors.brandSoft, line: colors.brand),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  alignment: .spaceBetween,
                  crossAxisAlignment: .center,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    Text(
                      'A new version is ready.',
                      style: texts.name.copyWith(color: colors.onBrandSoft),
                    ),
                    Semantics(
                      identifier: 'corsair_update_button',
                      child: RealmButton(
                        key: const ValueKey('corsair_update_button'),
                        onPressed: () => unawaited(_restart(context, updates)),
                        child: const Text('Update Now'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
