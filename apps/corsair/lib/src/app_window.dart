import 'dart:async';

import 'package:corsair_table/corsair_table.dart' show WholeScreen;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';

/// The window of the app, where it has one of its own. It remembers whether it
/// fills the screen. The other side is `windows/runner/window_controls.cpp` or
/// `macos/Runner/WindowControls.swift`.
class AppWindow extends ChangeNotifier implements WholeScreen {
  /// Reads from [_storage] what the player chose.
  AppWindow(this._storage);

  /// The window of the app, or `null` in a browser, which has its own controls.
  static AppWindow? open(AppStorage storage) =>
      !kIsWeb &&
          (defaultTargetPlatform == .windows || defaultTargetPlatform == .macOS)
      ? AppWindow(storage)
      : null;

  /// The way to the window.
  static const channel = MethodChannel('corsair/window');

  static const _name = 'window.fullscreen';

  final AppStorage _storage;
  bool _isFullscreen = false;
  bool _isDisposed = false;

  /// Whether the window fills the screen, without a frame.
  bool get isFullscreen => _isFullscreen;

  /// The keys that fill the screen on every page.
  static String get fullscreenKeys =>
      defaultTargetPlatform == .macOS ? 'Control + Command + F' : 'F11';

  /// Fills the screen if it did when the app was last used.
  Future<void> restore() async {
    channel.setMethodCallHandler(_onCall);
    if (_storage.read(_name) != null) {
      await setFullscreen(true);
    }
  }

  @override
  bool get isFilled => _isFullscreen;

  /// The next start does not repeat this, because it is only for a match.
  @override
  Future<void> fill({required bool isFilled}) =>
      setFullscreen(isFilled, isKept: false);

  /// Fills the screen, or goes back to a normal window. If it [isKept], the app
  /// starts like that the next time.
  Future<void> setFullscreen(bool value, {bool isKept = true}) async {
    if (value == _isFullscreen) return;
    _change(value);
    try {
      await channel.invokeMethod<void>('setFullscreen', value);
    } on PlatformException {
      _undo(value);
      return;
    } on MissingPluginException {
      _undo(value);
      return;
    }
    // Somebody can have changed it again meanwhile.
    if (_isFullscreen == value && isKept) _keep(value);
  }

  /// On a Mac, the player can change it without the app: with the green button
  /// of the window, or in the menu.
  Future<void> _onCall(MethodCall call) async {
    final MethodCall(:method, :arguments) = call;
    if (arguments is! bool || arguments == _isFullscreen) return;
    switch (method) {
      case 'fullscreenChanged':
        _change(arguments);
        _keep(arguments);
      // What the player wants stays for the next start.
      case 'fullscreenFailed':
        _change(arguments);
    }
  }

  void _keep(bool value) {
    if (value) {
      _storage.write(_name, 'true');
    } else {
      _storage.remove(_name);
    }
  }

  void _undo(bool value) {
    if (_isFullscreen == value) _change(!value);
  }

  void _change(bool value) {
    if (_isDisposed) return;
    _isFullscreen = value;
    notifyListeners();
  }

  /// Closes the app, as the button of the window does. It can still ask about
  /// unsaved changes.
  Future<void> close() async {
    try {
      await channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // Such as in tests.
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}

/// Gives [window] to the app in [child], and lets F11 switch to fullscreen and
/// back on every page.
class const AppWindowScope({
  required final AppWindow? window,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  /// The window of the app, or `null` if it has none of its own. [context] is
  /// built again when it changes.
  static AppWindow? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Window>()?.notifier;

  @override
  State<AppWindowScope> createState() => _AppWindowScopeState();
}

class _AppWindowScopeState extends State<AppWindowScope> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    final window = widget.window;
    if (window == null || event.logicalKey != LogicalKeyboardKey.f11) {
      return false;
    }
    if (event is KeyDownEvent) {
      unawaited(window.setFullscreen(!window.isFullscreen));
    }
    return true;
  }

  @override
  Widget build(BuildContext context) =>
      _Window(notifier: widget.window, child: widget.child);
}

class const _Window({required super.notifier, required super.child})
    extends InheritedNotifier<AppWindow>;
