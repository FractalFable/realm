import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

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
}) => showRealmSheet<void>(
  context: context,
  label: 'Action log',
  scrolls: false,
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
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: ActionLogSheet(
            entries: entries,
            p1Handle: p1Handle,
            p2Handle: p2Handle,
            viewerSeat: viewerSeat,
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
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
    this.onClose,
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

  /// Closes the log, where it lies above the table.
  final VoidCallback? onClose;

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
    final colors = context.colors;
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
                Text('Action Log', style: context.texts.name),
                const Spacer(),
                Text(
                  '${filtered.length} events',
                  style: context.texts.small.copyWith(color: colors.inkSoft),
                ),
                if (widget.onClose case final onClose?)
                  RealmIconButton(
                    key: const ValueKey('corsair_action_log_close'),
                    tooltip: 'Close',
                    icon: const Icon(RealmIcons.close),
                    onPressed: onClose,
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
                    child: RealmChip(
                      key: ValueKey(id),
                      selected: _filter == mode,
                      onSelected: (_) {
                        setState(() => _filter = mode);
                        WidgetsBinding.instance.addPostFrameCallback(
                          (_) => _scrollToEnd(true),
                        );
                      },
                      child: Text(label),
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
                        style: context.texts.body.copyWith(
                          color: colors.inkSoft,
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
    final colors = ctx.colors;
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
                  color: colors.brandSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    turn == 0 ? 'Setup' : 'Turn $turn',
                    style: context.texts.small.copyWith(
                      color: colors.onBrandSoft,
                      fontWeight: .w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(child: RealmDivider()),
            ],
          ),
        ),
        for (var i = 0; i < entries.length; i++) ...[
          _entryRow(ctx, entries[i]),
          if (i < entries.length - 1) const RealmDivider(space: 1),
        ],
      ],
    );
  }

  Widget _entryRow(BuildContext ctx, GameLogEntry entry) {
    final colors = ctx.colors;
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
    return RealmTile(
      padding: EdgeInsets.zero,
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.leafSoft,
          borderRadius: Leaf.small,
        ),
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Icon(icon, size: 16, color: colors.onLeafSoft),
        ),
      ),
      title: Text(entry.message),
      subtitle: Text(
        '$kindLabel · $actor · #${entry.sequence}$targetsSuffix',
        style: context.texts.small.copyWith(color: colors.inkSoft),
      ),
    );
  }
}

/// Maps a structured [GameLogEntry.kind] (or legacy `type`) to an icon and
/// short label. Unknown values fall back to a neutral icon and raw label.
(IconData, String) _logTypeMeta(String key) => switch (key) {
  'matchLifecycle' || 'matchStarted' => (RealmIcons.flagPennant, 'Match'),
  'turn' || 'turnStart' || 'phase' => (RealmIcons.clock, 'Turn'),
  'turnEnd' => (RealmIcons.skipForward, 'End Turn'),
  'draw' => (RealmIcons.cards, 'Draw'),
  'mulligan' => (RealmIcons.shuffle, 'Mulligan'),
  'play' || 'playCard' => (RealmIcons.plusSquare, 'Play'),
  'energy' || 'energyAttached' => (RealmIcons.lightning, 'Energy'),
  'attack' => (RealmIcons.crosshair, 'Attack'),
  'block' => (RealmIcons.shield, 'Block'),
  'counter' => (RealmIcons.magicWand, 'Counter'),
  'battle' => (RealmIcons.arrowsLeftRight, 'Battle'),
  'damage' => (RealmIcons.heartBreak, 'Damage'),
  'life' => (RealmIcons.heart, 'Life'),
  'ko' => (RealmIcons.close, 'KO'),
  'ability' || 'trigger' => (RealmIcons.lightning, 'Ability'),
  'search' => (RealmIcons.search, 'Search'),
  'gameOver' => (RealmIcons.trophy, 'Result'),
  _ => (RealmIcons.receipt, key.isEmpty ? 'Event' : key),
};
