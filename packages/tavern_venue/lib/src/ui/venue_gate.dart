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
  const VenueGate({required this.repository, required this.builder, super.key});

  /// Where the branding comes from.
  final VenueRepository repository;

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
          VenueReady(:final bootstrap) => builder(context, bootstrap),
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
