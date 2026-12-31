import 'dart:async';

import 'package:flutter/services.dart';

/// Whether files can be dropped on the app.
const canDropPictures = false;

const _channel = MethodChannel('corsair/pictures');

/// Calls [onPicture] with the picture that the player has copied, whenever they
/// press Ctrl+V. Returns what ends that.
VoidCallback listenForPictures(void Function(Uint8List bytes) onPicture) {
  var isOver = false;

  Future<void> paste() async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('paste');
      if (bytes != null && !isOver) onPicture(bytes);
    } on MissingPluginException {
      // Only Windows has it so far.
    } on PlatformException {
      // Another program holds the clipboard. The player presses it again.
    }
  }

  bool onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == .keyV &&
        HardwareKeyboard.instance.isControlPressed) {
      unawaited(paste());
    }
    // A text field may want it too.
    return false;
  }

  HardwareKeyboard.instance.addHandler(onKey);
  return () {
    isOver = true;
    HardwareKeyboard.instance.removeHandler(onKey);
  };
}
