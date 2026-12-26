import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/weather_cubit.dart';
import 'weather_strings.dart';

/// Says where the forecast comes from, as its license asks, or that there is
/// none. Belongs on every screen that shows the weather. Needs a [WeatherCubit]
/// above it.
class WeatherFooter extends StatelessWidget {
  /// Creates the footer.
  const WeatherFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = WeatherStrings.of(context);
    final style = context.texts.small.copyWith(color: context.colors.inkSoft);
    return switch (context.watch<WeatherCubit>().state) {
      WeatherLoading() => const SizedBox.shrink(),
      WeatherReady(:final forecast) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text('${strings.weather} · ${forecast.credit}', style: style),
      ),
      WeatherFailure() => Wrap(
        crossAxisAlignment: .center,
        spacing: 8,
        children: [
          Text(strings.failed, style: style),
          Semantics(
            identifier: 'tavern_weather_retry_button',
            child: RealmButton.quiet(
              key: const ValueKey('tavern_weather_retry_button'),
              onPressed: context.read<WeatherCubit>().load,
              child: Text(strings.retry),
            ),
          ),
        ],
      ),
    };
  }
}
