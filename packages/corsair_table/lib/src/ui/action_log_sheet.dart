import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Filter mode for entries displayed in [ActionLogSheet].
enum ActionLogFilter { all, mine, opponent }

/// Opens a modal bottom sheet displaying the turn-grouped, filterable
/// [ActionLogSheet].
Future<void> showActionLogSheet(
  BuildContext context, {
  required List<GameLogEntry> entries,
  required String p1Handle,
  required String p2Handle,
  PlayerSeat? viewerSeat,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (sheetContext) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyL): () {
        final focusContext = FocusManager.instance.primaryFocus?.context;
        if (focusContext != null &&
            (focusContext.widget is EditableText ||
                focusContext.findAncestorWidgetOfExactType<EditableText>() !=
                    null)) {
          return;
        }
        Navigator.of(sheetContext).pop();
      },
    },
    child: Focus(
      autofocus: true,
      child: FractionallySizedBox(
        heightFactor: 0.72,
        child: ActionLogSheet(
          entries: entries,
          p1Handle: p1Handle,
          p2Handle: p2Handle,
          viewerSeat: viewerSeat,
        ),
      ),
    ),
  ),
);

/// Turn-grouped, auto-scrolling action log with All / Mine / Opponent filters.
class ActionLogSheet extends StatefulWidget {
  /// Creates an [ActionLogSheet].
  const ActionLogSheet({
    required this.entries,
    required this.p1Handle,
    required this.p2Handle,
    this.viewerSeat,
    super.key,
  });

  /// Chronological public match log entries.
  final List<GameLogEntry> entries;

  /// Display handle for Player 1.
  final String p1Handle;

  /// Display handle for Player 2.
  final String p2Handle;

  /// Viewer's seat, or `null` when spectating.
  final PlayerSeat? viewerSeat;

  @override
  State<ActionLogSheet> createState() => _ActionLogSheetState();
}

class _ActionLogSheetState extends State<ActionLogSheet> {
  final ScrollController _scroll = ScrollController();
  ActionLogFilter _filter = .all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd(true));
  }

  @override
  void didUpdateWidget(covariant ActionLogSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entries.length > oldWidget.entries.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd(false));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd(bool force) {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    if (!force && pos.maxScrollExtent - pos.pixels > 160) return;
    if (force || MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(pos.maxScrollExtent);
    } else {
      _scroll.animateTo(
        pos.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mine = widget.viewerSeat ?? PlayerSeat.p1;
    final filtered = switch (_filter) {
      .all => widget.entries,
      .mine => [
        for (final e in widget.entries)
          if (e.actor == mine) e,
      ],
      .opponent => [
        for (final e in widget.entries)
          if (e.actor == mine.opponent) e,
      ],
    };
    final groups = <(int, List<GameLogEntry>)>[];
    for (final e in filtered) {
      if (groups.isEmpty || groups.last.$1 != e.turnNumber) {
        groups.add((e.turnNumber, [e]));
      } else {
        groups.last.$2.add(e);
      }
    }
    final spectator = widget.viewerSeat == null;
    final filters = [
      (ActionLogFilter.all, 'All', 'corsair_log_filter_all'),
      (
        ActionLogFilter.mine,
        spectator ? widget.p1Handle : 'Mine',
        'corsair_log_filter_mine',
      ),
      (
        ActionLogFilter.opponent,
        spectator ? widget.p2Handle : 'Opponent',
        'corsair_log_filter_opponent',
      ),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          key: const ValueKey('corsair_action_log_sheet'),
          crossAxisAlignment: .stretch,
          children: [
            Row(
              children: [
                Text('Action Log', style: theme.textTheme.titleMedium),
                const Spacer(),
                Text(
                  '${filtered.length} events',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (mode, label, id) in filters)
                  Semantics(
                    identifier: id,
                    selected: _filter == mode,
                    child: ChoiceChip(
                      key: ValueKey(id),
                      label: Text(label),
                      selected: _filter == mode,
                      onSelected: (_) {
                        setState(() => _filter = mode);
                        WidgetsBinding.instance.addPostFrameCallback(
                          (_) => _scrollToEnd(true),
                        );
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: groups.isEmpty
                  ? Center(
                      child: Text(
                        widget.entries.isEmpty
                            ? 'No events recorded yet.'
                            : 'No matching events.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      key: const ValueKey('corsair_action_log_list'),
                      controller: _scroll,
                      itemCount: groups.length,
                      itemBuilder: (ctx, i) =>
                          _turnGroup(ctx, groups[i].$1, groups[i].$2),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _turnGroup(BuildContext ctx, int turn, List<GameLogEntry> entries) {
    final theme = Theme.of(ctx);
    final scheme = theme.colorScheme;
    return Column(
      key: ValueKey('corsair_log_turn_$turn'),
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    turn == 0 ? 'Setup' : 'Turn $turn',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: .w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: Divider(color: scheme.outlineVariant)),
            ],
          ),
        ),
        for (var i = 0; i < entries.length; i++) ...[
          _entryRow(ctx, entries[i]),
          if (i < entries.length - 1) const Divider(height: 1),
        ],
      ],
    );
  }

  Widget _entryRow(BuildContext ctx, GameLogEntry entry) {
    final theme = Theme.of(ctx);
    final scheme = theme.colorScheme;
    final rawKey = (entry.kind != null && entry.kind!.isNotEmpty)
        ? entry.kind!
        : entry.type;
    final (icon, kindLabel) = _logTypeMeta(rawKey);
    final actor = switch (entry.actor) {
      .p1 => widget.p1Handle,
      .p2 => widget.p2Handle,
      null => 'Match',
    };
    final targetsSuffix = entry.targetInstanceIds.isEmpty
        ? ''
        : ' · ${entry.targetInstanceIds.length} target'
              '${entry.targetInstanceIds.length == 1 ? '' : 's'}';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 15,
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: Icon(icon, size: 16),
      ),
      title: Text(entry.message),
      subtitle: Text(
        '$kindLabel · $actor · #${entry.sequence}$targetsSuffix',
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Maps a structured [GameLogEntry.kind] (or legacy `type`) to an icon and
/// short label. Unknown values fall back to a neutral icon and raw label.
(IconData, String) _logTypeMeta(String key) => switch (key) {
  'matchLifecycle' || 'matchStarted' => (Icons.flag_outlined, 'Match'),
  'turn' || 'turnStart' || 'phase' => (Icons.schedule_outlined, 'Turn'),
  'turnEnd' => (Icons.skip_next_outlined, 'End Turn'),
  'draw' => (Icons.style_outlined, 'Draw'),
  'mulligan' => (Icons.shuffle_outlined, 'Mulligan'),
  'play' || 'playCard' => (Icons.add_box_outlined, 'Play'),
  'energy' || 'energyAttached' => (Icons.bolt_outlined, 'Energy'),
  'attack' => (Icons.gps_fixed_outlined, 'Attack'),
  'block' => (Icons.shield_outlined, 'Block'),
  'counter' => (Icons.auto_awesome_outlined, 'Counter'),
  'battle' => (Icons.compare_arrows_outlined, 'Battle'),
  'damage' => (Icons.heart_broken_outlined, 'Damage'),
  'life' => (Icons.favorite_border_outlined, 'Life'),
  'ko' => (Icons.close_outlined, 'KO'),
  'ability' || 'trigger' => (Icons.flash_on_outlined, 'Ability'),
  'search' => (Icons.search_outlined, 'Search'),
  'gameOver' => (Icons.emoji_events_outlined, 'Result'),
  _ => (Icons.receipt_long_outlined, key.isEmpty ? 'Event' : key),
};
