import 'dart:async';

import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/lobby_cubit.dart';
import 'lobby_panel.dart';

/// Formats a raw match [mode] identifier into a user-facing label.
String formatMatchMode(String mode) {
  final trimmed = mode.trim();
  return switch (trimmed.toLowerCase()) {
    'ranked' => 'Ranked',
    'casual' => 'Casual',
    'custom' || 'private' || 'room' => 'Custom',
    'bothsides' => 'Both Sides',
    'learning' => 'Learning Path',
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

  /// Ends the match for good, once the player has said that they mean it.
  Future<void> _close(BuildContext context) async {
    // The banner can go while this asks or waits, such as when the match ends.
    final cubit = context.read<LobbyCubit>();
    final toasts = RealmToasts.of(context);
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (dialogContext) => RealmDialog(
        key: const ValueKey('corsair_close_match_dialog'),
        title: const Text('Close this match?'),
        content: Text(
          'It is still going on. If you close it, you give up, and '
          '${activeMatch.opponentHandle} wins.',
        ),
        actions: [
          Semantics(
            identifier: 'corsair_close_match_cancel',
            child: RealmButton.quiet(
              key: const ValueKey('corsair_close_match_cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep It'),
            ),
          ),
          Semantics(
            identifier: 'corsair_close_match_confirm',
            child: RealmButton(
              key: const ValueKey('corsair_close_match_confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Give Up and Close'),
            ),
          ),
        ],
      ),
    );
    if (isSure != true || cubit.isClosed) {
      return;
    }
    if (await cubit.giveUpMatch(activeMatch.matchId) case final problem?) {
      toasts.show('The match did not close. $problem');
    }
  }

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
              borderRadius: Leaf.small,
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
                      borderRadius: Leaf.small,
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
                'Go back soon. Whoever is away for too long loses.',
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
    final closeButton = Semantics(
      identifier: 'corsair_lobby_close_match_button',
      child: RealmButton.outline(
        key: const ValueKey('corsair_lobby_close_match_button'),
        onPressed: () => unawaited(_close(context)),
        child: const Text('Close Match'),
      ),
    );

    return Semantics(
      liveRegion: true,
      label: 'Active match in progress',
      child: DecoratedBox(
        key: const ValueKey('corsair_lobby_rejoin_banner'),
        decoration: BoxDecoration(
          color: colors.brandSoft,
          borderRadius: Leaf.card,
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
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [rejoinButton, closeButton],
                    ),
                  ],
                );
              }
              return Row(
                spacing: 12,
                children: [
                  Expanded(child: infoRow),
                  closeButton,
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
    this.isSignedIn = true,
  });

  /// Whether the server says which [matches] there are.
  final bool isSignedIn;

  /// Spectatable matches currently in progress.
  final List<LiveMatchSummaryDto> matches;

  /// Invoked when the player taps Spectate on a match.
  final void Function(String matchId) onSpectate;

  @override
  Widget build(BuildContext context) {
    const key = ValueKey('corsair_lobby_live_matches_card');
    const title = 'Live Matches';
    if (matches.isEmpty) {
      return EmptyLobbyPanel(
        key: key,
        scene: .lighthouse,
        title: title,
        text: Text(
          isSignedIn
              ? 'No games to watch right now.'
              : 'Sign in to watch the matches of others.',
          key: const ValueKey('corsair_lobby_live_matches_empty'),
          style: context.texts.small,
        ),
      );
    }
    return LobbyPanel(
      key: key,
      scene: .lighthouse,
      title: title,
      trailing: RealmTag(
        key: const ValueKey('corsair_lobby_live_matches_count'),
        tone: .good,
        child: Text('${matches.length} live'),
      ),
      children: [
        for (final match in matches)
          _LiveMatchRow(match: match, onSpectate: onSpectate),
      ],
    );
  }
}

class _LiveMatchRow extends StatelessWidget {
  const _LiveMatchRow({required this.match, required this.onSpectate});

  final LiveMatchSummaryDto match;
  final void Function(String matchId) onSpectate;

  @override
  Widget build(BuildContext context) {
    final actionText = match.actionCount == 1
        ? '1 action'
        : '${match.actionCount} actions';
    return LobbyRow(
      key: ValueKey('corsair_lobby_live_match_${match.matchId}'),
      child: InfoWithAction(
        info: PlayersLine(
          p1: match.p1Handle,
          p2: match.p2Handle,
          details: Wrap(
            crossAxisAlignment: .center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '${formatMatchMode(match.mode)} · $actionText',
                style: context.texts.small,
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
        ),
        action: Semantics(
          identifier: 'corsair_lobby_spectate_live_${match.matchId}',
          label: 'Spectate ${match.p1Handle} vs ${match.p2Handle}',
          child: RealmButton.outline(
            key: ValueKey('corsair_lobby_spectate_live_${match.matchId}'),
            onPressed: () => onSpectate(match.matchId),
            icon: const Icon(RealmIcons.eye),
            child: const Text('Spectate'),
          ),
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
    final texts = context.texts;
    return LobbyPanel(
      key: const ValueKey('corsair_lobby_leaderboard_card'),
      scene: .summit,
      title: 'Leaderboard',
      trailing: entries.isEmpty
          ? null
          : loading
          ? Semantics(
              label: 'Loading leaderboard',
              child: const SizedBox(
                key: ValueKey('corsair_lobby_leaderboard_spinner'),
                width: 16,
                height: 16,
                child: RealmSpinner(),
              ),
            )
          : RealmTag(
              key: const ValueKey('corsair_lobby_leaderboard_count'),
              child: Text(
                '${entries.length} '
                '${entries.length == 1 ? 'player' : 'players'}',
              ),
            ),
      children: [
        Wrap(
          key: const ValueKey('corsair_lobby_leaderboard_mode'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final candidate in QueueMode.values)
              Semantics(
                identifier: 'corsair_lobby_leaderboard_${candidate.name}',
                child: RealmChip(
                  key: ValueKey('corsair_lobby_leaderboard_${candidate.name}'),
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
          style: texts.small,
        ),
        if (loading && entries.isEmpty)
          const Padding(
            key: ValueKey('corsair_lobby_leaderboard_loading'),
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: RealmSpinner()),
          )
        else if (entries.isEmpty)
          Text(
            'Standings unavailable offline or no rated matches recorded '
            'yet.',
            key: const ValueKey('corsair_lobby_leaderboard_empty'),
            style: texts.small,
          )
        else
          for (final entry in entries) _LeaderboardRow(entry: entry),
      ],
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
      1 => (bg: colors.brandSoft, border: colors.brand, fg: colors.onBrandSoft),
      2 => (bg: colors.leafSoft, border: colors.leaf, fg: colors.onLeafSoft),
      3 => (bg: colors.emberSoft, border: colors.ember, fg: colors.onEmberSoft),
      _ => (bg: colors.sunken, border: colors.line, fg: colors.ink),
    };

    return LobbyRow(
      key: ValueKey('corsair_lobby_leaderboard_row_${entry.accountId}'),
      isMarked: entry.rank == 1,
      child: Row(
        spacing: 10,
        children: [
          DecoratedBox(
            key: ValueKey('corsair_lobby_leaderboard_rank_${entry.accountId}'),
            decoration: BoxDecoration(
              color: palette.bg,
              borderRadius: Leaf.small,
              border: Border.all(color: palette.border),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 42),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Text(
                  '#${entry.rank}',
                  textAlign: .center,
                  style: texts.label.copyWith(color: palette.fg),
                ),
              ),
            ),
          ),
          PlayerBadge(handle: entry.handle),
          Expanded(
            child: Text(
              entry.handle,
              style: texts.name,
              maxLines: 1,
              overflow: .ellipsis,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .end,
              spacing: 2,
              children: [
                Text('${entry.mmr} MMR', style: texts.label),
                Wrap(
                  alignment: .end,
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
          ),
        ],
      ),
    );
  }
}
