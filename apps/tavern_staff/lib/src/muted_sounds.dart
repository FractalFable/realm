import 'package:flutter_bloc/flutter_bloc.dart';

/// Which screens stay silent on this device, by name. It lives above the
/// router, so that a sound that is off stays off when somebody leaves the
/// screen and comes back.
class MutedSounds extends Cubit<Set<String>> {
  /// Starts with every sound on.
  MutedSounds() : super(const {});

  /// Turns the sound of [screen] on or off.
  void set(String screen, {required bool isOn}) =>
      emit(isOn ? state.difference({screen}) : {...state, screen});
}
