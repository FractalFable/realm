import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:material_ui/material_ui.dart';

/// Prominent banner offering to rejoin a signed-in player's ongoing match.
class ActiveMatchRejoinBanner extends StatelessWidget {
  /// Creates an [ActiveMatchRejoinBanner].
  const ActiveMatchRejoinBanner({
    required this.activeMatch,
    required this.onRejoin,
    super.key,
  });

  /// Ongoing match metadata returned by the server.
  final ActiveMatchSummaryDto activeMatch;

  /// Invoked when the player taps Rejoin Match.
  final void Function(String matchId) onRejoin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final modeLabel = _formatMatchMode(activeMatch.mode);
    final seatLabel = activeMatch.seat == .p1 ? 'Seat 1' : 'Seat 2';

    return Semantics(
      liveRegion: true,
      label: 'Active match in progress',
      child: Material(
        key: const ValueKey('corsair_lobby_rejoin_banner'),
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            alignment: .spaceBetween,
            crossAxisAlignment: .center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: .min,
                spacing: 12,
                children: [
                  Icon(
                    Icons.sports_esports_outlined,
                    color: scheme.onPrimaryContainer,
                  ),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: .start,
                      spacing: 2,
                      children: [
                        Text(
                          'Active Match in Progress',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          'vs ${activeMatch.opponentHandle} · '
                          '$modeLabel · $seatLabel',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                          overflow: .ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Semantics(
                identifier: 'corsair_lobby_rejoin_match_button',
                child: FilledButton.icon(
                  key: const ValueKey('corsair_lobby_rejoin_match_button'),
                  onPressed: () => onRejoin(activeMatch.matchId),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Rejoin Match'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Card listing active spectatable matches from `/api/v1/matches/live`.
class LiveMatchesSection extends StatelessWidget {
  /// Creates a [LiveMatchesSection].
  const LiveMatchesSection({
    required this.matches,
    required this.onSpectate,
    super.key,
  });

  /// Spectatable matches currently in progress.
  final List<LiveMatchSummaryDto> matches;

  /// Invoked when the player taps Spectate on a match.
  final void Function(String matchId) onSpectate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const ValueKey('corsair_lobby_live_matches_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Text('Live Matches', style: theme.textTheme.titleMedium),
            if (matches.isEmpty)
              Padding(
                key: const ValueKey('corsair_lobby_live_matches_empty'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No live matches open for spectating right now.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Column(
                crossAxisAlignment: .stretch,
                spacing: 8,
                children: [
                  for (final match in matches)
                    _LiveMatchRow(match: match, onSpectate: onSpectate),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _LiveMatchRow extends StatelessWidget {
  const _LiveMatchRow({required this.match, required this.onSpectate});

  final LiveMatchSummaryDto match;
  final void Function(String matchId) onSpectate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final actionText = match.actionCount == 1
        ? '1 action'
        : '${match.actionCount} actions';

    return DecoratedBox(
      key: ValueKey('corsair_lobby_live_match_${match.matchId}'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: .start,
              spacing: 4,
              children: [
                Text(
                  '${match.p1Handle} vs ${match.p2Handle}',
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  '${_formatMatchMode(match.mode)} · $actionText',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Semantics(
              identifier: 'corsair_lobby_spectate_live_${match.matchId}',
              label: 'Spectate ${match.p1Handle} vs ${match.p2Handle}',
              child: OutlinedButton.icon(
                key: ValueKey('corsair_lobby_spectate_live_${match.matchId}'),
                onPressed: () => onSpectate(match.matchId),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Spectate'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Card displaying Casual/Ranked ladder standings with an offline fallback.
class LeaderboardSection extends StatelessWidget {
  /// Creates a [LeaderboardSection].
  const LeaderboardSection({
    required this.entries,
    required this.mode,
    required this.loading,
    required this.onSelectMode,
    super.key,
  });

  /// Ranked rows returned for [mode].
  final List<LeaderboardEntryDto> entries;

  /// Currently selected ladder mode.
  final QueueMode mode;

  /// Whether a leaderboard fetch for [mode] is currently in flight.
  final bool loading;

  /// Invoked when the player toggles between Casual and Ranked ladders.
  final void Function(QueueMode mode) onSelectMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      key: const ValueKey('corsair_lobby_leaderboard_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Text(
                    'Leaderboard',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (loading && entries.isNotEmpty)
                  Semantics(
                    label: 'Loading leaderboard',
                    child: const SizedBox(
                      key: ValueKey('corsair_lobby_leaderboard_spinner'),
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
              ],
            ),
            Wrap(
              key: const ValueKey('corsair_lobby_leaderboard_mode'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final candidate in QueueMode.values)
                  Semantics(
                    identifier: 'corsair_lobby_leaderboard_${candidate.name}',
                    child: ChoiceChip(
                      key: ValueKey(
                        'corsair_lobby_leaderboard_${candidate.name}',
                      ),
                      label: Text(candidate == .casual ? 'Casual' : 'Ranked'),
                      selected: mode == candidate,
                      onSelected: (_) {
                        if (mode != candidate) {
                          onSelectMode(candidate);
                        }
                      },
                    ),
                  ),
              ],
            ),
            if (loading && entries.isEmpty)
              const Padding(
                key: ValueKey('corsair_lobby_leaderboard_loading'),
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (entries.isEmpty)
              Padding(
                key: const ValueKey('corsair_lobby_leaderboard_empty'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Standings unavailable offline or no rated matches '
                  'recorded yet.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Column(
                crossAxisAlignment: .stretch,
                spacing: 6,
                children: [
                  for (final entry in entries) _LeaderboardRow(entry: entry),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _LeaderboardRow extends StatelessWidget {
  const _LeaderboardRow({required this.entry});

  final LeaderboardEntryDto entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return DecoratedBox(
      key: ValueKey('corsair_lobby_leaderboard_row_${entry.accountId}'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          spacing: 10,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 34),
              child: Text(
                '#${entry.rank}',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.primary,
                ),
              ),
            ),
            Expanded(
              child: Text(
                entry.handle,
                style: theme.textTheme.titleSmall,
                overflow: .ellipsis,
              ),
            ),
            Column(
              crossAxisAlignment: .end,
              spacing: 1,
              children: [
                Text('${entry.mmr} MMR', style: theme.textTheme.labelLarge),
                Text(
                  '${entry.wins}W–${entry.losses}L',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _formatMatchMode(String mode) {
  final trimmed = mode.trim();
  return switch (trimmed.toLowerCase()) {
    'ranked' => 'Ranked',
    'casual' => 'Casual',
    'custom' || 'private' || 'room' => 'Custom',
    _ =>
      trimmed.isEmpty
          ? 'Match'
          : '${trimmed[0].toUpperCase()}${trimmed.substring(1)}',
  };
}
