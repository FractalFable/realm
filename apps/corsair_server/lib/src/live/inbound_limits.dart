import 'dart:collection' show Queue;

/// How many messages came through one connection lately.
final class MessageWindow {
  final Queue<DateTime> _times = Queue<DateTime>();

  /// Whether another message at [now] is one of at most [maxMessages] in
  /// [window]. Those that are not allowed do not count.
  bool allows(DateTime now, int maxMessages, Duration window) {
    if (maxMessages <= 0) {
      return false;
    }
    if (_times.isNotEmpty && now.isBefore(_times.last)) {
      _times.clear();
    }
    final cutoff = now.subtract(window);
    while (_times.isNotEmpty && !_times.first.isAfter(cutoff)) {
      _times.removeFirst();
    }
    if (_times.length >= maxMessages) {
      return false;
    }
    _times.addLast(now);
    return true;
  }
}

/// Whether [text] takes more than [maxBytes] in UTF-8, without encoding it.
bool exceedsUtf8Bytes(String text, int maxBytes) {
  if (maxBytes < 0 || text.length > maxBytes) {
    return true;
  }
  var bytes = 0;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit <= 0x7F) {
      bytes += 1;
    } else if (unit <= 0x7FF) {
      bytes += 2;
    } else if (unit >= 0xD800 &&
        unit <= 0xDBFF &&
        i + 1 < text.length &&
        text.codeUnitAt(i + 1) >= 0xDC00 &&
        text.codeUnitAt(i + 1) <= 0xDFFF) {
      bytes += 4;
      i++;
    } else {
      bytes += 3;
    }
    if (bytes > maxBytes) {
      return true;
    }
  }
  return false;
}
