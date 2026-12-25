import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/venue_cubit.dart';
import '../repositories/venue_repository.dart';
import 'venue_strings.dart';

/// Starts an app once the venue's branding is known.
///
/// Until then it shows a neutral screen, never another venue's name or colors.
class VenueGate extends StatelessWidget {
  /// Creates a gate in front of the app that [builder] makes.
  const VenueGate({
    required this.repository,
    required this.builder,
    super.key,
    this.clock = DateTime.now,
  });

  /// Where the branding comes from.
  final VenueRepository repository;

  /// Tells the time.
  final DateTime Function() clock;

  /// Builds the whole app, including its [MaterialApp].
  final Widget Function(BuildContext context, VenueBootstrap bootstrap) builder;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) {
      final cubit = VenueCubit(repository);
      unawaited(cubit.load());
      return cubit;
    },
    child: BlocBuilder<VenueCubit, VenueState>(
      builder: (context, state) {
        final strings = VenueStrings.fromCode(
          WidgetsBinding.instance.platformDispatcher.locale.languageCode,
        );
        return switch (state) {
          VenueReady(:final bootstrap) => _OnReturn(
            clock: clock,
            onReturn: () => unawaited(context.read<VenueCubit>().refresh()),
            child: builder(context, bootstrap),
          ),
          VenueLoading() => _NeutralApp(
            child: CircularProgressIndicator(semanticsLabel: strings.loading),
          ),
          VenueFailure() => _NeutralApp(
            child: Column(
              mainAxisSize: .min,
              spacing: 16,
              children: [
                Text(strings.failed, textAlign: .center),
                Semantics(
                  identifier: 'tavern_venue_retry_button',
                  child: FilledButton(
                    key: const ValueKey('tavern_venue_retry_button'),
                    onPressed: context.read<VenueCubit>().load,
                    child: Text(strings.retry),
                  ),
                ),
              ],
            ),
          ),
        };
      },
    ),
  );
}

/// Notices when somebody comes back to the app, such as a guest who takes the
/// phone out again to order another round. The venue may offer something else by
/// then.
class _OnReturn extends StatefulWidget {
  const _OnReturn({
    required this.clock,
    required this.onReturn,
    required this.child,
  });

  final DateTime Function() clock;
  final VoidCallback onReturn;
  final Widget child;

  @override
  State<_OnReturn> createState() => _OnReturnState();
}

class _OnReturnState extends State<_OnReturn> {
  /// Not for every glance at another window.
  static const _atMostEvery = Duration(minutes: 1);

  late DateTime _last;
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _last = widget.clock();
    _listener = AppLifecycleListener(onResume: _resumed);
  }

  void _resumed() {
    final now = widget.clock();
    if (now.difference(_last) >= _atMostEvery) {
      _last = now;
      widget.onReturn();
    }
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _NeutralApp extends StatelessWidget {
  const _NeutralApp({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: _theme(.light),
    darkTheme: _theme(.dark),
    // Without a navigator, because that would replace the address that the real
    // app needs, such as an invite link.
    builder: (_, _) => Scaffold(
      body: Center(
        child: Padding(padding: const EdgeInsets.all(24), child: child),
      ),
    ),
  );

  /// Gray, so that it looks like nobody's brand.
  static ThemeData _theme(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: Colors.grey,
      brightness: brightness,
      dynamicSchemeVariant: .monochrome,
    ),
  );
}
