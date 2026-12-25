import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/weather_repository.dart';

/// What is known about the weather.
@immutable
sealed class WeatherState {
  const WeatherState();
}

/// The forecast is on its way.
final class WeatherLoading extends WeatherState {
  /// Creates a loading state.
  const WeatherLoading();
}

/// There is no forecast right now.
final class WeatherFailure extends WeatherState {
  /// Creates a failure.
  const WeatherFailure();
}

/// The forecast is there.
final class WeatherReady extends WeatherState {
  /// Creates a ready state for [forecast].
  const WeatherReady(this.forecast);

  /// What is coming.
  final WeatherForecastDto forecast;

  @override
  bool operator ==(Object other) =>
      other is WeatherReady && other.forecast == forecast;

  @override
  int get hashCode => forecast.hashCode;
}

/// Fetches the forecast for the venue.
class WeatherCubit extends Cubit<WeatherState> {
  /// Creates a cubit; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person.
  WeatherCubit(this._repository, {required this.onRefused})
    : super(const WeatherLoading());

  final WeatherRepository _repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  /// Fetches the forecast.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const WeatherLoading());
    final result = await _repository.fetch();
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused(); // Also after the person has left this section.
    }
    if (!isClosed) {
      emit(
        result.fold(
          onOk: WeatherReady.new,
          onErr: (_) => const WeatherFailure(),
        ),
      );
    }
  }
}
