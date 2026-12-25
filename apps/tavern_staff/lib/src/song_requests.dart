import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_songs_admin/tavern_songs_admin.dart';

/// Listens for song requests in every section of the app, so that the badge on
/// their section is right. It needs a [SongRequestRepository] above it.
class SongKeeper extends StatelessWidget {
  /// Creates the listener around [child], which does nothing unless [isOn].
  const SongKeeper({required this.isOn, required this.child, super.key});

  /// Whether the venue takes song requests.
  final bool isOn;

  /// What can show a [SongRequestsScreen].
  final Widget child;

  @override
  Widget build(BuildContext context) => isOn
      ? BlocProvider(
          lazy: false,
          create: (context) {
            // Answers can come after the person has signed out.
            final sessions = context.read<SessionCubit>();
            return SongRequestsCubit(
              context.read<SongRequestRepository>(),
              onRefused: () => unawaited(sessions.refresh()),
            )..start();
          },
          child: child,
        )
      : child;
}

/// The icon of the songs section, with how many songs wait.
class SongsIcon extends StatelessWidget {
  /// Creates the icon.
  const SongsIcon({required this.icon, super.key});

  /// What it looks like while nothing waits.
  final IconData icon;

  @override
  Widget build(BuildContext context) =>
      BlocSelector<SongRequestsCubit, SongRequestsState, int>(
        selector: (state) => state.waiting,
        builder: (_, count) => Badge.count(
          key: const ValueKey('tavern_staff_waiting_songs'),
          count: count,
          isLabelVisible: count > 0,
          child: Icon(icon),
        ),
      );
}
