import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_features_admin/tavern_features_admin.dart';

/// What the venue has turned on, for admins.
class VenueFeatures extends StatelessWidget {
  /// Creates the page. It needs a [FeatureRepository] above it.
  const VenueFeatures({required this.onChanged, super.key});

  /// Called after each change.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    // Answers can come after the admin has left this page.
    final sessions = context.read<SessionCubit>();
    return BlocProvider(
      create: (context) {
        final features = FeaturesCubit(
          context.read<FeatureRepository>(),
          onChanged: onChanged,
          onRefused: () => unawaited(sessions.refresh()),
        )..watch();
        unawaited(features.load());
        return features;
      },
      child: const FeaturesScreen(),
    );
  }
}

/// Hears when an admin turns something on or off on any device. It needs a
/// [FeatureRepository] above it.
class FeatureFollower extends StatefulWidget {
  /// Creates the listener around [child].
  const FeatureFollower({
    required this.onChanged,
    required this.child,
    super.key,
  });

  /// Called when something may have changed.
  final VoidCallback onChanged;

  /// The rest of the app.
  final Widget child;

  @override
  State<FeatureFollower> createState() => _FeatureFollowerState();
}

class _FeatureFollowerState extends State<FeatureFollower> {
  late final StreamSubscription<void> _changes;

  @override
  void initState() {
    super.initState();
    _changes = context.read<FeatureRepository>().changes().listen(
      (_) => widget.onChanged(),
    );
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
