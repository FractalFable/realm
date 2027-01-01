import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_cubit.dart';
import '../../cubit/table_state.dart';
import '../../sharing/match_sharing.dart';
import '../card_sort.dart';
import '../checkpoint_dialog.dart';
import '../deck_dialog.dart';
import '../reactions.dart';
import '../report_problem_dialog.dart';
import '../table_dialogs.dart';
import 'match_questions.dart';
import 'replay_dock.dart';
import 'table_messages.dart';
import 'table_status.dart';

/// The icons of the table: what is needed in a match, and a menu with the rest.
class const TableIcons({
  required final TableActive active,
  required final CardCatalog catalog,
  required final VoidCallback onToggleActionLog,
  required final CardSort handSort,

  /// Whether there may be a keyboard.
  required final bool hasShortcuts,

  /// Whether there is room for a button that marks a moment. Otherwise it is in
  /// the menu.
  required final bool hasMarkButton,

  /// Turns the coach on or off. `null` where there can be none.
  required final VoidCallback? onToggleCoach,
  required final bool isCoached,

  /// Whether this is a lesson, in which the coach is a teacher.
  required final bool isLesson,

  /// Whether there is room for a button that does it. Otherwise it is in the
  /// menu.
  required final bool hasCoachButton,

  /// Leaves only the cards on the page. `null` where that is not here.
  required final VoidCallback? onWatchView,

  /// Sorts the hand. Without it, a button beside the hand does that.
  final ValueChanged<CardSort>? onSortHand,
  final ValueChanged<BuildContext>? onOpenSettings,
  final ValueChanged<BuildContext>? onOpenMusic,

  /// Shows the treasures of both players, if nothing else on the page does.
  final VoidCallback? onOpenTreasures,
}) {
  String get _coachLabel => isLesson
      ? isCoached
            ? 'Turn off the teacher'
            : 'Turn on the teacher'
      : isCoached
      ? 'Turn off the coach'
      : active.mode == .online
      ? 'Ask the coach (the others see it)'
      : 'Ask the coach';

  List<Widget> build(BuildContext context) {
    final cubit = context.read<TableCubit>();
    return [
      if (active.hasReactions)
        ReactionButton(
          onSelected: active.reconnecting || active.emoteCoolingDown
              ? null
              : (emote) => unawaited(cubit.sendEmote(emote)),
        ),
      Semantics(
        identifier: 'corsair_combat_log',
        child: RealmIconButton(
          key: const ValueKey('corsair_combat_log'),
          tooltip: 'Action Log',
          icon: const Icon(RealmIcons.receipt),
          onPressed: onToggleActionLog,
        ),
      ),
      if (onWatchView case final onPressed?)
        WatchViewButton(isOn: false, onPressed: onPressed),
      if (onToggleCoach case final onToggle? when hasCoachButton)
        Semantics(
          identifier: 'corsair_coach',
          toggled: isCoached,
          child: RealmIconButton(
            key: const ValueKey('corsair_coach'),
            tooltip: _coachLabel,
            icon: const Icon(RealmIcons.robot),
            color: isCoached ? context.colors.rare : null,
            onPressed: onToggle,
          ),
        ),
      if (hasMarkButton && cubit.canMarkMoment)
        Semantics(
          identifier: 'corsair_mark_moment',
          child: RealmIconButton(
            key: const ValueKey('corsair_mark_moment'),
            tooltip: 'Set a checkpoint (M)',
            icon: const Icon(RealmIcons.flagPennant),
            onPressed: () => markMoment(context, cubit),
          ),
        ),
      if (_menu(context, cubit) case final options when options.isNotEmpty)
        Semantics(
          identifier: 'corsair_table_menu',
          child: RealmMenuButton<VoidCallback>(
            key: const ValueKey('corsair_table_menu'),
            tooltip: 'More',
            icon: switch (WatchersScope.of(context)) {
              0 => const Icon(RealmIcons.moreVertical),
              final count => WatchedMenuIcon(count: count),
            },
            onSelected: (run) => run(),
            options: options,
          ),
        ),
    ];
  }

  List<RealmOption<VoidCallback>> _menu(
    BuildContext context,
    TableCubit cubit,
  ) {
    RealmOption<VoidCallback> option(
      String id,
      String label,
      VoidCallback run, {
      IconData? icon,
    }) => RealmOption(
      key: ValueKey(id),
      identifier: id,
      value: run,
      icon: icon == null ? null : Icon(icon),
      child: Text(label),
    );
    return [
      // Whether others may watch is in the settings.
      if ((WatchersScope.of(context), onOpenSettings) case (
        final count && > 0,
        final onOpen?,
      ))
        option(
          'corsair_watchers',
          watchersText(count),
          () => onOpen(context),
          icon: RealmIcons.eye,
        ),
      if (onToggleCoach case final onToggle? when !hasCoachButton)
        option('corsair_coach', _coachLabel, onToggle, icon: RealmIcons.robot),
      if (deckOpener(context, active) case final onOpen?)
        option(
          'corsair_view_deck',
          '${active.ownerOf(active.bottomSeat)} deck',
          onOpen,
          icon: RealmIcons.cards,
        ),
      if (onOpenTreasures case final onOpen?)
        option(
          'corsair_treasures',
          'Treasures',
          onOpen,
          icon: RealmIcons.package,
        ),
      if (onSortHand case final onSort? when isSeated(active))
        for (final sort in CardSort.values)
          option(
            'corsair_hand_sort_${sort.name}',
            'Hand: ${sort.labelIn(catalog.words, unsorted: 'As drawn')}',
            () => onSort(sort),
            icon: sort == handSort ? RealmIcons.check : RealmIcons.arrowsDownUp,
          ),
      if (active.mode == .online)
        option(
          'corsair_mute_emotes_button',
          active.emotesMuted ? 'Show reactions' : 'Hide reactions',
          cubit.toggleMuteEmotes,
        ),
      if (onOpenMusic case final onOpen?)
        option(
          'corsair_table_music',
          'Music',
          () => onOpen(context),
          icon: RealmIcons.musicNotes,
        ),
      if (onOpenSettings case final onOpen?)
        option(
          'corsair_table_settings',
          'Settings',
          () => onOpen(context),
          icon: RealmIcons.settings,
        ),
      if (hasShortcuts)
        option(
          'corsair_shortcuts_help',
          'Keyboard shortcuts',
          () => unawaited(showShortcutsHelpDialog(context, catalog: catalog)),
        ),
      if (!hasMarkButton && cubit.canMarkMoment)
        option(
          'corsair_mark_moment',
          'Set a checkpoint',
          () => markMoment(context, cubit),
          icon: RealmIcons.flagPennant,
        ),
      if (active.isTry && cubit.canGoBackToCheckpoint) ...[
        // Without a checkpoint, it is a button at the end.
        option(
          'corsair_try_again',
          'Start this try again',
          cubit.tryAgain,
          icon: RealmIcons.arrowCounterClockwise,
        ),
        option(
          'corsair_menu_checkpoint',
          'Back to checkpoint',
          () => unawaited(goBackToCheckpoint(context, cubit)),
          icon: RealmIcons.flagPennant,
        ),
      ],
      if (!hasShortcuts &&
          !active.isTry &&
          hasLocalReplay(active, cubit) &&
          cubit.canGoBackToCheckpoint)
        option(
          'corsair_watch_local_replay',
          'Review match',
          () => reviewMatch(context, cubit),
          icon: RealmIcons.eye,
        ),
      if (hasLocalReplay(active, cubit))
        option(
          'corsair_copy_local_replay',
          'Copy replay',
          () => unawaited(copyLocalReplayJson(context, cubit)),
          icon: RealmIcons.copy,
        ),
      if (active.mode != .replay)
        option(
          'corsair_report_problem',
          'Report a problem',
          () => unawaited(showReportProblemDialog(context, cubit: cubit)),
        ),
      if (active.isPlaying)
        option('corsair_concede', 'Concede', () async {
          String? who;
          if (active.mode == .bothSides) {
            // Not that the table turns while the player is asked.
            cubit.skipOpponentSteps();
            if (cubit.state case final TableActive now) who = now.bottomHandle;
          }
          if (await confirmConcedeDialog(context, who: who)) {
            await cubit.concede();
          }
        }),
    ];
  }
}

/// Leaves the table, or goes from a try back to the replay it came from.
Widget? backButton(
  BuildContext context,
  TableActive active,
  VoidCallback? onLeave,
) {
  final onBack = active.isTry
      ? () => unawaited(context.read<TableCubit>().backToReplay())
      : onLeave;
  return onBack == null
      ? null
      : Semantics(
          identifier: 'corsair_back',
          child: RealmIconButton(
            key: const ValueKey('corsair_back'),
            tooltip: active.isTry ? 'Back to Review' : 'Back',
            icon: const Icon(RealmIcons.arrowLeft),
            onPressed: onBack,
          ),
        );
}

/// Says that the opponent is gone, and for how long they may be.
Widget? offlineChip(
  BuildContext context,
  TableActive active,
  int Function()? nowMs,
) {
  if (active.mode != .online || active.opponentConnected) return null;
  final colors = context.colors;
  return switch (active.opponentReconnectDeadlineMs) {
    final deadline? => DeadlineClock(
      deadlineMs: deadline,
      nowMs: nowMs,
      builder: (_, seconds) => HeaderBadge(
        key: const ValueKey('corsair_opponent_offline_chip'),
        label: 'Opponent offline · ${seconds}s',
        background: colors.dangerSoft,
        foreground: colors.onDangerSoft,
      ),
    ),
    null => HeaderBadge(
      label: 'Opponent Offline',
      background: colors.dangerSoft,
      foreground: colors.onDangerSoft,
    ),
  };
}

/// How long the player whose move it is may still take, in [style] until it gets
/// close. `null` without a limit.
Widget? turnClock(
  TableActive active,
  int Function()? nowMs, {
  required TextStyle style,

  /// Whether it is below the name of the opponent, so that the time of the other
  /// player needs a name.
  bool isBelowOpponent = false,
}) {
  final deadline = active.turnDeadline;
  if (deadline == null || active.projectedState.isGameOver) return null;
  final isOwn = deadline.seat == active.projectedState.viewer.seat;
  final who = isOwn ? 'you' : active.handleOf(deadline.seat);
  return DeadlineClock(
    deadlineMs: deadline.deadlineMs,
    nowMs: nowMs,
    builder: (context, seconds) {
      final time = '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
      final text = isBelowOpponent && deadline.seat == active.bottomSeat
          ? '${isOwn ? 'You' : active.bottomHandle}: $time'
          : time;
      if (seconds > _lowSeconds) {
        return Semantics(
          container: true,
          label: 'Time left for $who: $time',
          excludeSemantics: true,
          child: Row(
            key: const ValueKey('corsair_turn_clock'),
            mainAxisSize: .min,
            spacing: 3,
            children: [
              Icon(RealmIcons.clock, size: style.fontSize, color: style.color),
              Text(
                text,
                // No wider or narrower each second.
                style: style.copyWith(fontFeatures: const [.tabularFigures()]),
              ),
            ],
          ),
        );
      }
      return Semantics(
        container: true,
        // Read once, and not again each second.
        liveRegion: isOwn,
        label: isOwn
            ? 'Less than a minute left, or you lose'
            : 'Less than a minute left for $who',
        excludeSemantics: true,
        child: HeaderBadge(
          key: const ValueKey('corsair_turn_clock'),
          label: isOwn ? '$time or you lose' : text,
          background: context.colors.danger,
          foreground: context.colors.onDanger,
        ),
      );
    },
  );
}

/// From when on the time that is left stands out.
const _lowSeconds = 60;
