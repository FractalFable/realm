import 'dart:io';

import 'package:relic/relic.dart';

/// Counts requests per client address in fixed windows, in memory.
///
/// All addresses share one window, so memory is freed each time it rolls over.
/// Every server process counts on its own.
class RateLimiter({
  required final int maxRequests,
  final Duration window = const Duration(minutes: 1),
  final DateTime Function() clock = DateTime.now,

  /// Whether the server sits behind a reverse proxy that appends the real
  /// client address to `X-Forwarded-For`. Leave `false` when clients connect
  /// directly, or they could choose their own address.
  final bool trustProxy = false,
}) {
  this {
    if (maxRequests < 1) {
      throw ArgumentError.value(maxRequests, 'maxRequests', 'Must be >= 1.');
    }
  }

  final Map<String, int> _counts = {};
  DateTime? _windowEnd;

  /// Counts [request] and returns whether it is within the limit.
  bool allow(Request request) => allowKey(clientKey(request));

  /// Counts one request for [key] and returns whether it is within the limit.
  bool allowKey(String key) {
    _roll();
    final count = (_counts[key] ?? 0) + 1;
    _counts[key] = count;
    return count <= maxRequests;
  }

  /// Whether [allowKey] would still allow [key]. This counts nothing, so that a
  /// server can count only what went wrong, such as a mistyped code.
  bool hasRoom(String key) {
    _roll();
    return (_counts[key] ?? 0) < maxRequests;
  }

  void _roll() {
    final now = clock();
    final end = _windowEnd;
    // The second check ends the window early if the clock was set back.
    if (end == null || !now.isBefore(end) || end.difference(now) > window) {
      _counts.clear();
      _windowEnd = now.add(window);
    }
  }

  /// The address [request] is counted under.
  String clientKey(Request request) {
    if (trustProxy) {
      // The last entry is the one our own proxy added.
      final forwarded = request.headers['x-forwarded-for']?.lastOrNull;
      final last = forwarded?.split(',').last.trim();
      if (last != null && last.isNotEmpty) {
        return addressKey(last);
      }
    }
    return addressKey('${request.connectionInfo.remote.address}');
  }

  /// Groups IPv6 by /64, because one client usually controls all of it.
  static String addressKey(String address) {
    final bytes = InternetAddress.tryParse(address)?.rawAddress;
    if (bytes == null || bytes.length == 4) {
      return address;
    }
    final isMappedIPv4 =
        bytes.take(10).every((b) => b == 0) &&
        bytes[10] == 0xff &&
        bytes[11] == 0xff;
    return isMappedIPv4
        ? bytes.skip(12).join('.')
        : bytes.take(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
