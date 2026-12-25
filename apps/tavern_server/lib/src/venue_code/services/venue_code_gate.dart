import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show Request;
import 'package:tavern_core/tavern_core.dart';

/// Lets in guests at a table who know the venue's code.
///
/// The code is short, so nobody may try many. There is one gate for everything
/// that needs the code, or each would allow as many tries again.
class VenueCodeGate({required bool trustProxy}) {
  // Only wrong ones count, and for each address on its own, or somebody far
  // away could keep a table from ordering.
  final _wrongCodes = RateLimiter(
    maxRequests: 10,
    window: const Duration(minutes: 10),
    trustProxy: trustProxy,
  );

  /// Says why a guest at [table] who sent [request] with the code that they
  /// have [given] cannot go on while the right one is [now], or `null`.
  ApiError? check(
    Request request,
    TableCode table, {
    required VenueCode? given,
    required VenueCode? now,
  }) {
    if (given == null) {
      return _missing;
    }
    final key = '${table.value} ${_wrongCodes.clientKey(request)}';
    if (!_wrongCodes.hasRoom(key)) {
      return _blocked; // Also for the right one, or guessing would go on.
    }
    if (given == now) {
      return null;
    }
    _wrongCodes.allowKey(key);
    return _wrong;
  }
}

final _missing = ApiError(
  code: .forbidden,
  message: 'Enter the code that is on display in the venue.',
  fieldErrors: const {'venueCode': 'missing'},
);
final _wrong = ApiError(
  code: .forbidden,
  message: 'This is not the code of the venue, or not any more.',
  fieldErrors: const {'venueCode': 'wrong'},
);
final _blocked = ApiError(
  code: .forbidden,
  message: 'Too many wrong codes. Try again in ten minutes.',
  fieldErrors: const {'venueCode': 'blocked'},
);
