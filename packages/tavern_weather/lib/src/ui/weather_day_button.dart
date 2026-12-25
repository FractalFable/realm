import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/weather_cubit.dart';
import '../weather_day.dart';
import 'weather_strings.dart';

/// The weather on [day] in short. Opens the hours of the day. Shows nothing if
/// there is no forecast for it. Needs a [WeatherCubit] above it.
class WeatherDayButton extends StatelessWidget {
  /// Creates the button for [day], which [dayName] names.
  const WeatherDayButton({required this.day, required this.dayName, super.key});

  /// Only its date counts.
  final DateTime day;

  /// What the app calls the day, such as `Monday, Dec 28`.
  final String dayName;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WeatherCubit>().state;
    final weather = state is WeatherReady
        ? WeatherDay.of(state.forecast, day)
        : null;
    if (weather == null) {
      return const SizedBox.shrink();
    }
    final strings = WeatherStrings.of(context);
    final rain = strings.millimeters(weather.precipitation);
    final id = 'tavern_weather_day_${day.weekday}';
    return Semantics(
      identifier: id,
      child: TextButton.icon(
        key: ValueKey(id),
        style: TextButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
          minimumSize: const Size(48, 48),
        ),
        icon: Icon(weatherIcon(weather.kind)),
        label: Text(
          [strings.range(weather), ?rain].join(' · '),
          semanticsLabel: [
            '${strings.weather}: ${strings.kind(weather.kind)}',
            strings.range(weather),
            ?rain,
          ].join(', '),
        ),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _HoursDialog(weather: weather, dayName: dayName),
        ),
      ),
    );
  }
}

class _HoursDialog extends StatelessWidget {
  const _HoursDialog({required this.weather, required this.dayName});

  final WeatherDay weather;
  final String dayName;

  @override
  Widget build(BuildContext context) {
    final strings = WeatherStrings.of(context);
    return AlertDialog(
      key: const ValueKey('tavern_weather_dialog'),
      title: Text(dayName),
      scrollable: true,
      content: Column(
        children: [for (final hours in weather.hours) _row(context, hours)],
      ),
      actions: [
        Semantics(
          identifier: 'tavern_weather_close_button',
          child: TextButton(
            key: const ValueKey('tavern_weather_close_button'),
            onPressed: () => Navigator.pop(context),
            child: Text(strings.close),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, WeatherHours hours) {
    final strings = WeatherStrings.of(context);
    final theme = Theme.of(context);
    final weather = hours.weather;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          spacing: 12,
          children: [
            Icon(
              weatherIcon(weather.kind),
              color: theme.colorScheme.onSurfaceVariant,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(hours.time, style: theme.textTheme.bodyLarge),
                  Text(
                    [
                      strings.kind(weather.kind),
                      ?strings.millimeters(weather.precipitation),
                      strings.windSpeed(weather.windSpeed),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${weather.temperature.round()}°',
              style: theme.textTheme.titleMedium,
            ),
          ],
        ),
      ),
    );
  }
}
