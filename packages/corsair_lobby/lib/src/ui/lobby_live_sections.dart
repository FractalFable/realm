import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Formats a raw match [mode] identifier into a user-facing label.
String formatMatchMode(String mode) {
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

/// Returns a concise ladder description for [mode].
String leaderboardModeDescription(QueueMode mode) => switch (mode) {
  .ranked => 'Competitive ladder ranked by MMR across rated matches.',
  .casual => 'Unrated ladder tracking casual match ratings and records.',
};

/// Formats a player's win rate from [wins] and [losses], clamping negatives.
String formatWinRate(int wins, int losses) {
  final safeWins = wins < 0 ? 0 : wins;
  final safeLosses = losses < 0 ? 0 : losses;
  final total = safeWins + safeLosses;
  if (total == 0) {
    return '—';
  }
  return '${((safeWins * 100) / total).round()}% WR';
}

/// Returns a coarse match pacing label based on [actionCount].
String liveMatchStageLabel(int actionCount) {
  if (actionCount <= 0) return 'Opening';
  if (actionCount < 15) return 'Early game';
  if (actionCount < 35) return 'Mid game';
  return 'Late game';
}

/// Returns the semantic tag tone corresponding to [actionCount].
RealmTone liveMatchStageTone(int actionCount) {
  if (actionCount <= 0) return .calm;
  if (actionCount < 15) return .good;
  if (actionCount < 35) return .brand;
  return .attention;
}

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
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final modeLabel = formatMatchMode(activeMatch.mode);
    final seatLabel = activeMatch.seat == .p1 ? 'Seat 1' : 'Seat 2';

    final infoRow = Row(
      crossAxisAlignment: .start,
      spacing: 12,
      children: [
        ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.brand,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Icon(
                RealmIcons.gameController,
                color: colors.onBrand,
                size: 20,
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            spacing: 2,
            children: [
              Wrap(
                crossAxisAlignment: .center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    'Active Match in Progress',
                    style: texts.name.copyWith(color: colors.onBrandSoft),
                  ),
                  DecoratedBox(
                    key: const ValueKey('corsair_lobby_rejoin_status_tag'),
                    decoration: BoxDecoration(
                      color: colors.brand,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        'Live',
                        style: texts.tiny.copyWith(color: colors.onBrand),
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'vs ${activeMatch.opponentHandle} · $modeLabel · $seatLabel',
                style: texts.small.copyWith(color: colors.onBrandSoft),
                maxLines: 2,
                overflow: .ellipsis,
              ),
              Text(
                'Reconnect before the disconnect grace timer expires.',
                key: const ValueKey('corsair_lobby_rejoin_hint'),
                style: texts.tiny.copyWith(color: colors.onBrandSoft),
              ),
            ],
          ),
        ),
      ],
    );

    final rejoinButton = Semantics(
      identifier: 'corsair_lobby_rejoin_match_button',
      child: RealmButton(
        key: const ValueKey('corsair_lobby_rejoin_match_button'),
        onPressed: () => onRejoin(activeMatch.matchId),
        icon: const Icon(RealmIcons.signIn),
        child: const Text('Rejoin Match'),
      ),
    );

    return Semantics(
      liveRegion: true,
      label: 'Active match in progress',
      child: DecoratedBox(
        key: const ValueKey('corsair_lobby_rejoin_banner'),
        decoration: BoxDecoration(
          color: colors.brandSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.brand),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 520) {
                return Column(
                  crossAxisAlignment: .stretch,
                  spacing: 12,
                  children: [
                    infoRow,
                    Align(alignment: .centerStart, child: rejoinButton),
                  ],
                );
              }
              return Row(
                spacing: 12,
                children: [
                  Expanded(child: infoRow),
                  rejoinButton,
                ],
              );
            },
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
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);

    return RealmCard(
      key: const ValueKey('corsair_lobby_live_matches_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 8,
              children: [
                ExcludeSemantics(
                  child: Icon(RealmIcons.eye, size: 18, color: colors.brand),
                ),
                Expanded(child: Text('Live Matches', style: texts.name)),
                if (matches.isNotEmpty)
                  RealmTag(
                    key: const ValueKey('corsair_lobby_live_matches_count'),
                    tone: .good,
                    child: Text('${matches.length} live'),
                  ),
              ],
            ),
            if (matches.isEmpty)
              DecoratedBox(
                key: const ValueKey('corsair_lobby_live_matches_empty'),
                decoration: BoxDecoration(
                  color: colors.sunken,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.line),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: .start,
                    spacing: 10,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          RealmIcons.eye,
                          size: 18,
                          color: colors.inkSoft,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: .start,
                          spacing: 2,
                          children: [
                            Text(
                              'No live matches open for spectating right now.',
                              style: texts.body.copyWith(color: colors.ink),
                            ),
                            Text(
                              'Spectatable matches appear here once two '
                              'players start a game.',
                              style: texts.small.copyWith(
                                color: colors.inkSoft,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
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
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final actionText = match.actionCount == 1
        ? '1 action'
        : '${match.actionCount} actions';
    final accentColor = switch (match.mode.trim().toLowerCase()) {
      'ranked' => colors.brand,
      'casual' => colors.leaf,
      'custom' || 'private' || 'room' => colors.ember,
      _ => colors.lineStrong,
    };

    final infoRow = Row(
      spacing: 10,
      children: [
        ExcludeSemantics(
          child: Container(
            width: 4,
            height: 36,
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            spacing: 4,
            children: [
              Text(
                '${match.p1Handle} vs ${match.p2Handle}',
                style: texts.name,
                maxLines: 1,
                overflow: .ellipsis,
              ),
              Wrap(
                crossAxisAlignment: .center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    '${formatMatchMode(match.mode)} · $actionText',
                    style: texts.small.copyWith(color: colors.inkSoft),
                  ),
                  RealmTag(
                    key: ValueKey(
                      'corsair_lobby_live_match_stage_${match.matchId}',
                    ),
                    tone: liveMatchStageTone(match.actionCount),
                    child: Text(liveMatchStageLabel(match.actionCount)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final spectateButton = Semantics(
      identifier: 'corsair_lobby_spectate_live_${match.matchId}',
      label: 'Spectate ${match.p1Handle} vs ${match.p2Handle}',
      child: RealmButton.outline(
        key: ValueKey('corsair_lobby_spectate_live_${match.matchId}'),
        onPressed: () => onSpectate(match.matchId),
        icon: const Icon(RealmIcons.eye),
        child: const Text('Spectate'),
      ),
    );

    return DecoratedBox(
      key: ValueKey('corsair_lobby_live_match_${match.matchId}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: .stretch,
                spacing: 10,
                children: [
                  infoRow,
                  Align(alignment: .centerStart, child: spectateButton),
                ],
              );
            }
            return Row(
              spacing: 12,
              children: [
                Expanded(child: infoRow),
                spectateButton,
              ],
            );
          },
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
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);

    return RealmCard(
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
                ExcludeSemantics(
                  child: Icon(RealmIcons.trophy, size: 18, color: colors.brand),
                ),
                Expanded(child: Text('Leaderboard', style: texts.name)),
                if (loading && entries.isNotEmpty)
                  Semantics(
                    label: 'Loading leaderboard',
                    child: const SizedBox(
                      key: ValueKey('corsair_lobby_leaderboard_spinner'),
                      width: 16,
                      height: 16,
                      child: RealmSpinner(),
                    ),
                  )
                else if (!loading && entries.isNotEmpty)
                  RealmTag(
                    key: const ValueKey('corsair_lobby_leaderboard_count'),
                    child: Text(
                      '${entries.length} '
                      '${entries.length == 1 ? 'player' : 'players'}',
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
                    child: RealmChip(
                      key: ValueKey(
                        'corsair_lobby_leaderboard_${candidate.name}',
                      ),
                      selected: mode == candidate,
                      onSelected: (_) {
                        if (mode != candidate) {
                          onSelectMode(candidate);
                        }
                      },
                      child: Text(candidate == .casual ? 'Casual' : 'Ranked'),
                    ),
                  ),
              ],
            ),
            Text(
              leaderboardModeDescription(mode),
              key: const ValueKey('corsair_lobby_leaderboard_mode_hint'),
              style: texts.small.copyWith(color: colors.inkSoft),
            ),
            if (loading && entries.isEmpty)
              const Padding(
                key: ValueKey('corsair_lobby_leaderboard_loading'),
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: RealmSpinner()),
              )
            else if (entries.isEmpty)
              DecoratedBox(
                key: const ValueKey('corsair_lobby_leaderboard_empty'),
                decoration: BoxDecoration(
                  color: colors.sunken,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.line),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: .start,
                    spacing: 10,
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          RealmIcons.trophy,
                          size: 18,
                          color: colors.inkSoft,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Standings unavailable offline or no rated matches '
                          'recorded yet.',
                          style: texts.body.copyWith(color: colors.ink),
                        ),
                      ),
                    ],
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
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final palette = switch (entry.rank) {
      1 => (
        bg: colors.brandSoft,
        border: colors.brand,
        fg: colors.onBrandSoft,
        rowBorder: colors.brand,
      ),
      2 => (
        bg: colors.leafSoft,
        border: colors.leaf,
        fg: colors.onLeafSoft,
        rowBorder: colors.line,
      ),
      3 => (
        bg: colors.emberSoft,
        border: colors.ember,
        fg: colors.onEmberSoft,
        rowBorder: colors.line,
      ),
      _ => (
        bg: colors.sunken,
        border: colors.line,
        fg: colors.ink,
        rowBorder: colors.line,
      ),
    };

    return DecoratedBox(
      key: ValueKey('corsair_lobby_leaderboard_row_${entry.accountId}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.rowBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          spacing: 10,
          children: [
            DecoratedBox(
              key: ValueKey(
                'corsair_lobby_leaderboard_rank_${entry.accountId}',
              ),
              decoration: BoxDecoration(
                color: palette.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: palette.border),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 42),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    '#${entry.rank}',
                    textAlign: .center,
                    style: texts.label.copyWith(color: palette.fg),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                entry.handle,
                style: texts.name,
                maxLines: 1,
                overflow: .ellipsis,
              ),
            ),
            Column(
              crossAxisAlignment: .end,
              spacing: 2,
              children: [
                Text('${entry.mmr} MMR', style: texts.label),
                Row(
                  mainAxisSize: .min,
                  spacing: 6,
                  children: [
                    Text(
                      '${entry.wins}W–${entry.losses}L',
                      style: texts.small.copyWith(color: colors.inkSoft),
                    ),
                    Text(
                      formatWinRate(entry.wins, entry.losses),
                      key: ValueKey(
                        'corsair_lobby_leaderboard_winrate_${entry.accountId}',
                      ),
                      style: texts.tiny.copyWith(color: colors.inkSoft),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
