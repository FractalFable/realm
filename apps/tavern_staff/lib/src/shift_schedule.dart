import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_shifts/tavern_shifts.dart';
import 'package:tavern_weather/tavern_weather.dart';

/// The shift schedule, with the weather. Everyone sees it, and admins plan it.
class ShiftSchedule extends StatelessWidget {
  /// Creates the section. It needs a [ShiftRepository] and a
  /// [WeatherRepository] above it.
  const ShiftSchedule({required this.hasWeather, super.key});

  /// Whether the venue wants the weather forecast.
  final bool hasWeather;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionCubit>().state;
    if (session is! SignedIn) {
      return const SizedBox.shrink();
    }
    // Answers can come after the person has left this section.
    final sessions = context.read<SessionCubit>();
    void onRefused() => unawaited(sessions.refresh());
    return MultiBlocProvider(
      // An admin can turn the forecast on or off at any time.
      key: ValueKey(hasWeather),
      providers: [
        BlocProvider(
          create: (context) {
            final shifts = ShiftsCubit(
              context.read<ShiftRepository>(),
              today: DateTime.now(),
              onRefused: onRefused,
            );
            unawaited(shifts.load());
            return shifts;
          },
        ),
        if (hasWeather)
          BlocProvider(
            create: (context) {
              final weather = WeatherCubit(
                context.read<WeatherRepository>(),
                onRefused: onRefused,
              );
              unawaited(weather.load());
              return weather;
            },
          ),
      ],
      child: ShiftsScreen(
        ownId: session.session.accountId,
        isAdmin: session.session.role == .admin,
        dayNote: hasWeather
            ? (day, name) => WeatherDayButton(day: day, dayName: name)
            : null,
        footer: hasWeather ? const WeatherFooter() : null,
      ),
    );
  }
}
