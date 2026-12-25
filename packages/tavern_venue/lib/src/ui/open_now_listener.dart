import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/opening_hours_cubit.dart';

/// Tells [onChecked] whether the venue is open: once the hours are known, and
/// then every minute. Asks for the hours again if they could not be fetched.
///
/// Needs an [OpeningHoursCubit] above it.
class OpenNowListener extends StatefulWidget {
  /// Creates a listener around [child].
  const OpenNowListener({
    required this.onChecked,
    required this.child,
    super.key,
    this.clock = DateTime.now,
  });

  /// Called with whether the venue is open, or `null` if it has said nothing
  /// about that day. Never while something is being built.
  final ValueChanged<bool?> onChecked;

  /// What to show.
  final Widget child;

  /// Tells the time, for guests in the venue's time zone.
  final DateTime Function() clock;

  @override
  State<OpenNowListener> createState() => _OpenNowListenerState();
}

class _OpenNowListenerState extends State<OpenNowListener> {
  late final Timer _everyMinute;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    _everyMinute = Timer.periodic(const Duration(minutes: 1), (_) => _check());
  }

  @override
  void dispose() {
    _everyMinute.cancel();
    _retry?.cancel();
    super.dispose();
  }

  void _check() {
    if (!mounted) {
      return;
    }
    _retry?.cancel();
    final cubit = context.read<OpeningHoursCubit>();
    switch (cubit.state) {
      case OpeningHoursReady(:final hours):
        widget.onChecked(hours.isOpenAt(widget.clock()));
      case OpeningHoursFailure():
        _retry = Timer(const Duration(seconds: 10), () async {
          await cubit.load();
          // The same failure again is no change that the listener hears of.
          if (cubit.state is OpeningHoursFailure) {
            _check();
          }
        });
      case OpeningHoursLoading():
        break;
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<OpeningHoursCubit, OpeningHoursState>(
        listener: (_, _) => _check(),
        child: widget.child,
      );
}
