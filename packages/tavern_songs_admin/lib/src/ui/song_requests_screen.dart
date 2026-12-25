import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/song_requests_cubit.dart';
import 'song_requests_strings.dart';

/// The songs that guests want to hear: first those that wait, oldest first, and
/// then those that staff have decided about, newest first. Needs a
/// [SongRequestsCubit] above it.
class SongRequestsScreen extends StatelessWidget {
  /// Creates the screen.
  const SongRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = SongRequestsStrings.of(context);
    final cubit = context.watch<SongRequestsCubit>();
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Semantics(
          header: true,
          child: Text(
            strings.title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        Expanded(
          child: switch (cubit.state) {
            SongRequestsLoading() => Center(
              child: CircularProgressIndicator(semanticsLabel: strings.loading),
            ),
            SongRequestsFailure(:final error) => _Failure(
              text: strings.explain(error),
              retry: strings.retry,
              onRetry: cubit.retry,
            ),
            final SongRequestsReady ready => _list(context, ready, strings),
          },
        ),
      ],
    );
  }

  Widget _list(
    BuildContext context,
    SongRequestsReady ready,
    SongRequestsStrings strings,
  ) {
    final waiting = [
      for (final request in ready.requests)
        if (request.status == .waiting) request,
    ];
    final decided = [
      for (final request in ready.requests.reversed)
        if (request.status != .waiting) request,
    ];
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    Widget card(SongRequestDto request) => _RequestCard(
      key: ValueKey('tavern_songs_${request.id}'),
      request: request,
      isSending: ready.sending.contains(request.id),
      strings: strings,
    );
    return Align(
      alignment: .topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          key: const ValueKey('tavern_songs_list'),
          children: [
            if (ready.isOutdated)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    strings.outdated,
                    style: TextStyle(color: colorScheme.error),
                  ),
                ),
              ),
            if (waiting.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  decided.isEmpty ? strings.empty : strings.nothingWaits,
                ),
              ),
            ...waiting.map(card),
            if (decided.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Semantics(
                  header: true,
                  child: Text(strings.decided, style: textTheme.titleMedium),
                ),
              ),
            ...decided.map(card),
          ],
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.isSending,
    required this.strings,
    super.key,
  });

  final SongRequestDto request;
  final bool isSending;
  final SongRequestsStrings strings;

  Future<void> _decide(BuildContext context, SongRequestStatus status) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<SongRequestsCubit>().setStatus(
      request.id,
      status,
    );
    if (error != null && messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(strings.explain(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final SongDto(:title, :artist) = request.song;
    final isWaiting = request.status == .waiting;
    Widget button(
      SongRequestStatus status,
      String label, {
      bool isMain = false,
    }) {
      // Tests find a song by its table and title.
      final id = 'tavern_songs_${status.name}_${request.table.name}_$title';
      final onPressed = isSending ? null : () => _decide(context, status);
      final text = Text(label, semanticsLabel: '$label: $title');
      return Semantics(
        identifier: id,
        child: isMain
            ? FilledButton(
                key: ValueKey('${status.name} ${request.id}'),
                onPressed: onPressed,
                child: text,
              )
            : TextButton(
                key: ValueKey('${status.name} ${request.id}'),
                onPressed: onPressed,
                child: text,
              ),
      );
    }

    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 16,
          runSpacing: 8,
          children: [
            Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                Text(title, style: textTheme.titleMedium),
                if (artist != null) Text(artist),
                Text(
                  [
                    if (!isWaiting) strings.status(request.status),
                    strings.origin(request),
                  ].join(' · '),
                  style: textTheme.bodySmall,
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: isWaiting
                  ? [
                      button(.declined, strings.decline),
                      button(.played, strings.play, isMain: true),
                    ]
                  : [button(.waiting, strings.putBack)],
            ),
          ],
        ),
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({
    required this.text,
    required this.retry,
    required this.onRetry,
  });

  final String text;
  final String retry;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: .min,
      spacing: 16,
      children: [
        Semantics(liveRegion: true, child: Text(text, textAlign: .center)),
        Semantics(
          identifier: 'tavern_songs_retry_button',
          child: FilledButton(
            key: const ValueKey('tavern_songs_retry_button'),
            onPressed: onRetry,
            child: Text(retry),
          ),
        ),
      ],
    ),
  );
}
