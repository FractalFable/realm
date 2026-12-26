import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/venue_clock.dart';
import '../repositories/happy_hour_repository.dart';

/// Says when things on the menu cost less.
class HappyHourService(
  final HappyHourRepository _happyHours,
  final VenueClock _clock, {

  /// Whether the venue has turned them on, and has a clock.
  required final bool Function() _isOn,
}) {
  /// Every happy hour.
  Future<HappyHoursDto> load() async =>
      HappyHoursDto(isOn: _isOn(), happyHours: await _happyHours.load());

  /// Those that are on at this moment.
  Future<List<HappyHourDto>> now() async {
    final all = _isOn() ? await _happyHours.load() : const <HappyHourDto>[];
    if (all.isEmpty) {
      return const [];
    }
    final (:local, moment: _) = await _clock.now();
    return [
      for (final happyHour in all)
        if (happyHour.isOnAt(local)) happyHour,
    ];
  }

  /// Adds or changes one. The account [by] does it.
  Future<ApiResult<void>> save(
    HappyHourDto happyHour, {
    required String by,
  }) async =>
      // Postgres cannot store such a character.
      happyHour.categoryIds?.any((id) => id.contains('\u0000')) ?? false
      ? Err(
          ApiError(
            code: .validationFailed,
            message: 'There is no such category.',
            fieldErrors: const {'categoryIds': 'invalid'},
          ),
        )
      : await _happyHours.save(happyHour, by: by);

  /// Removes one. The account [by] does it.
  Future<ApiResult<void>> delete(String id, {required String by}) =>
      _happyHours.delete(id, by: by);
}
