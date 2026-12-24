import 'dart:js_interop';

import 'package:web/web.dart';

AudioContext? _context;

/// Plays a short sound for a new order or call: two notes, the second higher.
///
/// A browser stays silent until somebody has tapped on the page once.
void playChime() {
  try {
    final context = _context ??= AudioContext();
    // Every time, because only a tap can wake it up.
    context.resume().toDart.ignore();
    for (final (index, frequency) in const [880, 1320].indexed) {
      final start = context.currentTime + index * 0.18;
      final volume = context.createGain()..connect(context.destination);
      volume.gain
        ..setValueAtTime(0.4, start)
        ..exponentialRampToValueAtTime(0.001, start + 0.5);
      context.createOscillator()
        ..frequency.value = frequency
        ..connect(volume)
        ..start(start)
        ..stop(start + 0.5);
    }
    // An order must show up also in a browser that cannot play anything.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {}
}
