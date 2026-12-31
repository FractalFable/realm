import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

/// Whether files can be dropped on the app.
const canDropPictures = true;

/// Calls [onPicture] with each picture that the player pastes, or drops on the
/// page. Returns what ends that.
VoidCallback listenForPictures(void Function(Uint8List bytes) onPicture) {
  var isOver = false;

  Future<void> take(web.DataTransfer? data) async {
    final files = data?.files;
    if (files == null) return;
    for (var i = 0; i < files.length; i++) {
      final file = files.item(i);
      if (file == null || !file.type.startsWith('image/')) continue;
      final buffer = await file.arrayBuffer().toDart;
      if (!isOver) onPicture(buffer.toDart.asUint8List());
      return;
    }
  }

  final onPaste = ((web.ClipboardEvent event) {
    unawaited(take(event.clipboardData));
  }).toJS;
  // Without this, the browser leaves the app and opens the file.
  final onDragOver = ((web.DragEvent event) => event.preventDefault()).toJS;
  final onDrop = ((web.DragEvent event) {
    event.preventDefault();
    unawaited(take(event.dataTransfer));
  }).toJS;
  final listeners = {'paste': onPaste, 'dragover': onDragOver, 'drop': onDrop};
  for (final MapEntry(:key, :value) in listeners.entries) {
    web.window.addEventListener(key, value);
  }
  return () {
    isOver = true;
    for (final MapEntry(:key, :value) in listeners.entries) {
      web.window.removeEventListener(key, value);
    }
  };
}
