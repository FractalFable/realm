import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/takeaway_cubit.dart';
import 'board_strings.dart';

/// Tells staff whether guests can order without a table, and lets them pause
/// that. Needs a [TakeawayCubit] above it.
class TakeawayBar extends StatelessWidget {
  /// Creates the bar.
  const TakeawayBar({super.key});

  Future<void> _setPaused(
    BuildContext context,
    BoardStrings strings, {
    required bool isPaused,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<TakeawayCubit>().setPaused(
      isPaused: isPaused,
    );
    if (error != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings.takeawayNotChanged)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = BoardStrings.of(context);
    final state = context.watch<TakeawayCubit>().state;
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final (text, needsAttention) = switch (state) {
      TakeawayLoading() => (strings.takeawayLoading, false),
      TakeawayFailure() => (strings.takeawayUnknown, true),
      TakeawayReady(takeaway: TakeawayDto(isPaused: true)) => (
        strings.takeawayPaused,
        true,
      ),
      TakeawayReady(takeaway: TakeawayDto(isVenueOpen: false)) => (
        strings.takeawayClosed,
        false,
      ),
      TakeawayReady() => (strings.takeawayOpen, false),
    };
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 16,
          children: [
            Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                Text(strings.takeaway, style: textTheme.titleSmall),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    text,
                    key: const ValueKey('tavern_board_takeaway_status'),
                    style: textTheme.bodySmall?.copyWith(
                      color: needsAttention ? colorScheme.error : null,
                    ),
                  ),
                ),
              ],
            ),
            if (state case TakeawayReady(:final takeaway, :final isChanging))
              Semantics(
                identifier: 'tavern_board_takeaway_button',
                child: TextButton(
                  key: const ValueKey('tavern_board_takeaway_button'),
                  onPressed: isChanging
                      ? null
                      : () => unawaited(
                          _setPaused(
                            context,
                            strings,
                            isPaused: !takeaway.isPaused,
                          ),
                        ),
                  child: Text(
                    takeaway.isPaused
                        ? strings.resumeTakeaway
                        : strings.pauseTakeaway,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
