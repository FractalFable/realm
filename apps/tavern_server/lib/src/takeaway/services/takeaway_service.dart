import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../venue/repositories/venue_repository.dart';
import '../repositories/takeaway_repository.dart';

/// Says whether guests can order without a table, and lets staff pause that.
class TakeawayService(
  final TakeawayRepository _takeaway,
  final VenueRepository _venue, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,

  /// Tells the time.
  final DateTime Function() _clock = DateTime.now,
}) {
  /// How it is now.
  Future<TakeawayDto> load() async {
    final venue = await _venue.load();
    final (:isPaused, :localTime) = await _takeaway.load(_clock());
    return TakeawayDto(
      // A venue that has entered no hours takes orders at any time.
      isVenueOpen: venue.openingHours.isOpenAt(localTime) ?? true,
      isPaused: isPaused,
    );
  }

  /// Why a new order cannot be taken now, or `null` if it can.
  Future<ApiError?> refusal() async => switch (await load()) {
    TakeawayDto(isVenueOpen: false) => _closed,
    TakeawayDto(isPaused: true) => _paused,
    _ => null,
  };

  /// Pauses takeaway, or takes orders again.
  Future<TakeawayDto> setPaused({required bool isPaused}) async {
    await _takeaway.setPaused(isPaused: isPaused);
    _onChanged?.call();
    return await load();
  }
}

final _closed = ApiError(
  code: .conflict,
  message: 'The venue is closed.',
  fieldErrors: const {'takeaway': 'closed'},
);
final _paused = ApiError(
  code: .conflict,
  message: 'The venue takes no orders without a table right now.',
  fieldErrors: const {'takeaway': 'paused'},
);
