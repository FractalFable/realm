import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_state.dart';
import 'card_art.dart';
import 'card_preview.dart';
import 'log_text.dart';

/// Filter mode for entries displayed in [ActionLogSheet].
enum ActionLogFilter { all, mine, opponent }

/// Category filter for entries displayed in [ActionLogSheet].
enum ActionLogCategory { all, combat, plays, abilities }

enum _LogTone { neutral, play, ability, combat, danger, result }

const _combatKeys = <String>{
  'attack',
  'attackDeclared',
  'attackRedirected',
  'block',
  'blockerDeclared',
  'counter',
  'counterPlayed',
  'counterEventPlayed',
  'battle',
  'attackBlockedOrDefended',
  'attackHit',
  'damage',
  'lifeTaken',
  'lifeBanished',
  'lifeTriggerRevealed',
  'life',
  'lifeAddedToHand',
  'ko',
  'characterKo',
};

const _playKeys = <String>{
  'play',
  'playCard',
  'cardPlayed',
  'energy',
  'energyAttached',
  'draw',
  'move',
};

const _abilityKeys = <String>{
  'ability',
  'trigger',
  'abilityActivated',
  'abilityTriggered',
  'lifeTriggerActivated',
  'search',
  'searchResolved',
  'state',
};

String _entryKey(GameLogEntry entry) =>
    (entry.kind != null && entry.kind!.isNotEmpty) ? entry.kind! : entry.type;

String _turnLabel(int turn) => turn == 0 ? 'Setup' : 'Turn $turn';

String _actorLabel(PlayerSeat? actor, String p1Handle, String p2Handle) =>
    switch (actor) {
      .p1 => p1Handle,
      .p2 => p2Handle,
      null => 'Match',
    };

List<(int, List<GameLogEntry>)> _groupEntriesByTurn(
  List<GameLogEntry> entries,
) {
  final groups = <(int, List<GameLogEntry>)>[];
  for (final e in entries) {
    if (groups.isEmpty || groups.last.$1 != e.turnNumber) {
      groups.add((e.turnNumber, [e]));
    } else {
      groups.last.$2.add(e);
    }
  }
  return groups;
}

bool _matchesCategory(GameLogEntry entry, ActionLogCategory category) {
  final key = _entryKey(entry);
  return switch (category) {
    .all => true,
    .combat => _combatKeys.contains(key),
    .plays => _playKeys.contains(key),
    .abilities => _abilityKeys.contains(key),
  };
}

/// Formats [entries] as a plain-text transcript grouped by turn.
///
/// Returns an empty string when [entries] is empty.
String formatActionLogText({
  required List<GameLogEntry> entries,
  required String p1Handle,
  required String p2Handle,
  required GameWords words,
  PlayerSeat? viewerSeat,
}) {
  if (entries.isEmpty) {
    return '';
  }
  final groups = _groupEntriesByTurn(entries);
  final buffer = StringBuffer();
  for (var g = 0; g < groups.length; g++) {
    final (turn, turnEntries) = groups[g];
    if (g > 0) {
      buffer.writeln();
    }
    buffer.writeln('=== ${_turnLabel(turn)} ===');
    for (var i = 0; i < turnEntries.length; i++) {
      final entry = turnEntries[i];
      final (_, kindLabel, _) = _logEntryMeta(entry, words);
      final actor = _actorLabel(entry.actor, p1Handle, p2Handle);
      // Others read this too, so whoever has a name is not "you".
      final text = entry.textFor(
        p1Handle: p1Handle,
        p2Handle: p2Handle,
        you: switch (viewerSeat) {
          .p1 when p1Handle == namelessPlayer => .p1,
          .p2 when p2Handle == namelessPlayer => .p2,
          _ => null,
        },
      );
      final line = '[#${entry.sequence}] $kindLabel ($actor): $text';
      if (g < groups.length - 1 || i < turnEntries.length - 1) {
        buffer.writeln(line);
      } else {
        buffer.write(line);
      }
    }
  }
  return buffer.toString();
}

/// Opens a modal bottom sheet displaying the turn-grouped, filterable
/// [ActionLogSheet].
Future<void> showActionLogSheet(
  BuildContext context, {
  required ProjectedGameState match,
  required String p1Handle,
  required String p2Handle,
  required CardCatalog catalog,
  PlayerSeat? viewerSeat,

  /// The match whenever it has changed, so that the log goes on.
  Stream<ProjectedGameState>? updates,

  /// Draws the cards that get large. The sheet is not below the table.
  CardArtBuilder? artBuilder,

  /// See [ActionLogSheet.storage].
  AppStorage? storage,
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
          child: CardArtScope(
            builder: artBuilder,
            child: CardPreviewHost(
              child: StreamBuilder(
                stream: updates,
                initialData: match,
                builder: (context, latest) => ActionLogSheet(
                  entries: (latest.data ?? match).log,
                  p1Handle: p1Handle,
                  p2Handle: p2Handle,
                  viewerSeat: viewerSeat,
                  words: catalog.words,
                  cards: LogCards(
                    catalog: catalog,
                    match: latest.data ?? match,
                  ),
                  storage: storage,
                  onClose: () => Navigator.of(sheetContext).pop(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Turn-grouped, auto-scrolling action log with actor/category filters,
/// transcript copy, and jump-to-latest navigation.
class ActionLogSheet extends StatefulWidget {
  /// Creates an [ActionLogSheet].
  const ActionLogSheet({
    required this.entries,
    required this.p1Handle,
    required this.p2Handle,
    required this.words,
    this.viewerSeat,
    this.cards,
    this.storage,
    this.onClose,
    this.titleBuilder,
    this.isNarrow = false,
    super.key,
  });

  /// Whether it is in a narrow column, where the filters would take the room
  /// of the log. A button shows them.
  final bool isNarrow;

  /// Chronological public match log entries.
  final List<GameLogEntry> entries;

  /// Display handle for Player 1.
  final String p1Handle;

  /// Display handle for Player 2.
  final String p2Handle;

  /// Viewer's seat, or `null` when spectating.
  final PlayerSeat? viewerSeat;

  /// What the game calls its parts.
  final GameWords words;

  /// Finds the cards that the entries name. Without it, names are plain text.
  final LogCards? cards;

  /// Where the device keeps whether the player wants pictures of cards.
  final AppStorage? storage;

  /// Closes the log, where it lies above the table.
  final VoidCallback? onClose;

  /// Puts the row with the title into what moves the window of the log.
  final Widget Function(Widget title)? titleBuilder;

  @override
  State<ActionLogSheet> createState() => _ActionLogSheetState();
}

class _ActionLogSheetState extends State<ActionLogSheet> {
  static const _picturesKey = 'log.pictures';

  final ScrollController _scroll = ScrollController();
  ActionLogFilter _filter = .all;
  ActionLogCategory _category = .all;
  bool _copied = false;
  Timer? _copiedTimer;
  bool _showJumpToLatest = false;

  /// Whether the filters can be seen in a narrow column.
  bool _showsFilters = false;

  /// Whether cards are small pictures instead of names.
  late bool _showsPictures = widget.storage?.read(_picturesKey) != null;

  /// Whether the newest entry is in view, so that the log goes on to the next.
  /// Whoever has scrolled up to read is left there.
  bool _follows = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd());
  }

  @override
  void didUpdateWidget(covariant ActionLogSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entries.length > oldWidget.entries.length) {
      WidgetsBinding.instance.addPostFrameCallback(
        // The way back to the end can be needed without any scrolling.
        (_) => _follows ? _scrollToEnd() : _onScroll(),
      );
    }
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    _follows = pos.extentAfter < 8;
    if (_showJumpToLatest == _follows) {
      setState(() => _showJumpToLatest = !_follows);
    }
  }

  /// Goes to the latest entry. How long the list is becomes known only as its
  /// rows are laid out, so this looks again up to [tries] times.
  void _scrollToEnd({int tries = 8}) {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    if (tries > 0 && pos.extentAfter > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Unless the player has scrolled since then.
        if (_follows) _scrollToEnd(tries: tries - 1);
      });
      WidgetsBinding.instance.scheduleFrame();
    }
    _scroll.jumpTo(pos.maxScrollExtent);
    _follows = true;
    if (_showJumpToLatest) {
      setState(() => _showJumpToLatest = false);
    }
  }

  void _togglePictures() {
    final follows = _follows;
    setState(() => _showsPictures = !_showsPictures);
    if (_showsPictures) {
      widget.storage?.write(_picturesKey, 'true');
    } else {
      widget.storage?.remove(_picturesKey);
    }
    // The rows have another height now.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => follows ? _scrollToEnd() : _onScroll(),
    );
  }

  Future<void> _copyLog(List<GameLogEntry> entries) async {
    await Clipboard.setData(
      ClipboardData(
        text: formatActionLogText(
          entries: entries,
          p1Handle: widget.p1Handle,
          p2Handle: widget.p2Handle,
          words: widget.words,
          viewerSeat: widget.viewerSeat,
        ),
      ),
    );
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final mine = widget.viewerSeat ?? PlayerSeat.p1;
    final filtered = [
      for (final e in widget.entries)
        if (switch (_filter) {
              .all => true,
              .mine => e.actor == mine,
              .opponent => e.actor == mine.opponent,
            } &&
            _matchesCategory(e, _category))
          e,
    ];
    final groups = _groupEntriesByTurn(filtered);
    final spectator = widget.viewerSeat == null;
    final isFiltered = _filter != .all || _category != .all;
    final countLabel = isFiltered
        ? '${filtered.length} of ${widget.entries.length}'
        : counted(filtered.length, 'event');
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
    const categories = [
      (ActionLogCategory.all, 'All types', 'corsair_log_category_all'),
      (ActionLogCategory.combat, 'Combat', 'corsair_log_category_combat'),
      (ActionLogCategory.plays, 'Plays', 'corsair_log_category_plays'),
      (
        ActionLogCategory.abilities,
        'Abilities',
        'corsair_log_category_abilities',
      ),
    ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            key: const ValueKey('corsair_action_log_sheet'),
            crossAxisAlignment: .stretch,
            children: [
              (widget.titleBuilder ?? (title) => title)(
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.isNarrow ? 'Log' : 'Action Log',
                        style: context.texts.name,
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      countLabel,
                      style: context.texts.small.copyWith(
                        color: colors.inkSoft,
                      ),
                    ),
                    if (widget.isNarrow)
                      Semantics(
                        identifier: 'corsair_log_filters_button',
                        toggled: _showsFilters,
                        child: RealmIconButton(
                          key: const ValueKey('corsair_log_filters_button'),
                          tooltip: 'Filters',
                          icon: const Icon(RealmIcons.sliders),
                          // Also while they are put away, they leave out a part
                          // of the log.
                          color: _showsFilters || isFiltered
                              ? colors.brand
                              : null,
                          onPressed: () =>
                              setState(() => _showsFilters = !_showsFilters),
                        ),
                      ),
                    Semantics(
                      identifier: 'corsair_log_copy_button',
                      child: RealmIconButton(
                        key: const ValueKey('corsair_log_copy_button'),
                        tooltip: _copied
                            ? 'Copied action log'
                            : 'Copy action log',
                        icon: Icon(
                          _copied ? RealmIcons.check : RealmIcons.copy,
                        ),
                        onPressed: filtered.isEmpty
                            ? null
                            : () => unawaited(_copyLog(filtered)),
                      ),
                    ),
                    if (widget.onClose case final onClose?)
                      Semantics(
                        identifier: 'corsair_action_log_close',
                        child: RealmIconButton(
                          key: const ValueKey('corsair_action_log_close'),
                          tooltip: 'Close',
                          icon: const Icon(RealmIcons.close),
                          onPressed: onClose,
                        ),
                      ),
                  ],
                ),
              ),
              if (!widget.isNarrow || _showsFilters) ...[
                const SizedBox(height: 8),
                // In a low window they scroll, and most of the room is for the log.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * 0.4),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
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
                                    setState(() {
                                      _filter = mode;
                                      _showJumpToLatest = false;
                                    });
                                    WidgetsBinding.instance
                                        .addPostFrameCallback(
                                          (_) => _scrollToEnd(),
                                        );
                                  },
                                  child: Text(label),
                                ),
                              ),
                            if (widget.cards != null)
                              Semantics(
                                identifier: 'corsair_log_pictures_button',
                                selected: _showsPictures,
                                child: RealmChip(
                                  key: const ValueKey(
                                    'corsair_log_pictures_button',
                                  ),
                                  selected: _showsPictures,
                                  onSelected: (_) => _togglePictures(),
                                  icon: const Icon(RealmIcons.image),
                                  child: const Text('Pictures'),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 0,
                          children: [
                            for (final (category, label, id) in categories)
                              Semantics(
                                identifier: id,
                                selected: _category == category,
                                child: RealmChip(
                                  key: ValueKey(id),
                                  selected: _category == category,
                                  onSelected: (_) {
                                    setState(() {
                                      _category = category;
                                      _showJumpToLatest = false;
                                    });
                                    WidgetsBinding.instance
                                        .addPostFrameCallback(
                                          (_) => _scrollToEnd(),
                                        );
                                  },
                                  child: Text(label),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Expanded(
                child: groups.isEmpty
                    ? Center(
                        child: widget.entries.isEmpty
                            ? Text(
                                'No events recorded yet.',
                                style: context.texts.body.copyWith(
                                  color: colors.inkSoft,
                                ),
                              )
                            : Column(
                                mainAxisSize: .min,
                                children: [
                                  Text(
                                    'No matching events.',
                                    style: context.texts.body.copyWith(
                                      color: colors.inkSoft,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Semantics(
                                    identifier: 'corsair_log_clear_filters',
                                    child: RealmButton.quiet(
                                      key: const ValueKey(
                                        'corsair_log_clear_filters',
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _filter = .all;
                                          _category = .all;
                                          _showJumpToLatest = false;
                                        });
                                        WidgetsBinding.instance
                                            .addPostFrameCallback(
                                              (_) => _scrollToEnd(),
                                            );
                                      },
                                      child: const Text('Clear filters'),
                                    ),
                                  ),
                                ],
                              ),
                      )
                    : Stack(
                        children: [
                          NotificationListener<ScrollMetricsNotification>(
                            // The end can come into view because the window has
                            // grown, and go out of it because it is smaller.
                            onNotification: (_) {
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) => _follows ? _scrollToEnd() : _onScroll(),
                              );
                              return false;
                            },
                            child: ListView.builder(
                              key: const ValueKey('corsair_action_log_list'),
                              controller: _scroll,
                              itemCount: groups.length,
                              // One turn at a time. The button copies it all.
                              itemBuilder: (ctx, i) => RealmSelectionArea(
                                child: _turnGroup(
                                  ctx,
                                  groups[i].$1,
                                  groups[i].$2,
                                ),
                              ),
                            ),
                          ),
                          if (_showJumpToLatest)
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Semantics(
                                identifier: 'corsair_log_jump_latest',
                                child: RealmButton.soft(
                                  key: const ValueKey(
                                    'corsair_log_jump_latest',
                                  ),
                                  icon: const Icon(RealmIcons.arrowDown),
                                  onPressed: _scrollToEnd,
                                  child: const Text('Latest'),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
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
                    _turnLabel(turn),
                    style: context.texts.small.copyWith(
                      color: colors.onBrandSoft,
                      fontWeight: .w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(child: RealmDivider()),
              const SizedBox(width: 8),
              Text(
                counted(entries.length, 'event'),
                key: ValueKey('corsair_log_turn_count_$turn'),
                style: context.texts.small.copyWith(color: colors.inkSoft),
              ),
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
    final (icon, kindLabel, tone) = _logEntryMeta(entry, widget.words);
    final (bgColor, fgColor) = _toneColors(colors, tone);
    final actor = _actorLabel(entry.actor, widget.p1Handle, widget.p2Handle);
    final parts = entry.partsFor(
      p1Handle: widget.p1Handle,
      p2Handle: widget.p2Handle,
      you: widget.viewerSeat,
    );
    // Nothing that the sentence above says already.
    final namesActor =
        entry.actor != null && parts.any((part) => part.player == entry.actor);
    final targetsSuffix = entry.targetInstanceIds.length < 2
        ? ''
        : ' · ${entry.targetInstanceIds.length} targets';
    return RealmTile(
      padding: EdgeInsets.zero,
      leading: DecoratedBox(
        key: ValueKey('corsair_log_icon_${entry.sequence}'),
        decoration: BoxDecoration(color: bgColor, borderRadius: Leaf.small),
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Icon(icon, size: 16, color: fgColor),
        ),
      ),
      title: LogText(
        entry: entry,
        parts: parts,
        words: widget.words,
        near: widget.viewerSeat ?? .p1,
        cards: widget.cards,
        iconRoom: 46,
        showsPictures: _showsPictures,
      ),
      subtitle: Text(
        '$kindLabel${namesActor ? '' : ' · $actor'} · '
        '#${entry.sequence}$targetsSuffix',
        style: context.texts.small.copyWith(color: colors.inkSoft),
      ),
    );
  }
}

(Color, Color) _toneColors(RealmColors colors, _LogTone tone) => switch (tone) {
  .neutral => (colors.sunken, colors.ink),
  .play => (colors.leafSoft, colors.onLeafSoft),
  .ability => (colors.brandSoft, colors.onBrandSoft),
  .combat => (colors.emberSoft, colors.onEmberSoft),
  .danger => (colors.dangerSoft, colors.onDangerSoft),
  .result => (colors.brand, colors.onBrand),
};

/// Maps a [GameLogEntry] to an icon, short label, and semantic tone.
///
/// Checks specific `type` values first where `GameEngine` groups distinct
/// lifecycle events under `kind: 'matchLifecycle'`.
(IconData, String, _LogTone) _logEntryMeta(
  GameLogEntry entry,
  GameWords words,
) {
  if (entry.type == 'matchEnded' || entry.type == 'gameOver') {
    return (RealmIcons.trophy, 'Result', .result);
  }
  if (entry.type == 'mulligan') {
    return (RealmIcons.shuffle, 'Mulligan', .neutral);
  }
  final rawKey = _entryKey(entry);
  return switch (rawKey) {
    'matchLifecycle' ||
    'matchStarted' ||
    'turnOrderChosen' => (RealmIcons.flagPennant, 'Match', .neutral),
    'turn' ||
    'turnStart' ||
    'turnStarted' ||
    'phase' => (RealmIcons.clock, 'Turn', .neutral),
    'turnEnd' => (RealmIcons.skipForward, 'End Turn', .neutral),
    'draw' => (RealmIcons.cards, 'Draw', .neutral),
    'mulligan' => (RealmIcons.shuffle, 'Mulligan', .neutral),
    'play' ||
    'playCard' ||
    'cardPlayed' => (RealmIcons.plusSquare, 'Play', .play),
    'energy' ||
    'energyAttached' => (RealmIcons.lightning, words.energy, .ability),
    'attack' ||
    'attackDeclared' ||
    'attackRedirected' => (RealmIcons.crosshair, 'Attack', .combat),
    'block' || 'blockerDeclared' => (RealmIcons.shield, 'Block', .combat),
    'counter' ||
    'counterPlayed' ||
    'counterEventPlayed' => (RealmIcons.magicWand, words.counter, .combat),
    'battle' ||
    'attackBlockedOrDefended' ||
    'attackHit' => (RealmIcons.arrowsLeftRight, 'Battle', .combat),
    'damage' ||
    'lifeTaken' ||
    'lifeBanished' ||
    'lifeTriggerRevealed' => (RealmIcons.heartBreak, 'Damage', .danger),
    'life' || 'lifeAddedToHand' => (RealmIcons.heart, words.life, .play),
    'ko' || 'characterKo' => (RealmIcons.close, words.knockedOut, .danger),
    'ability' ||
    'trigger' ||
    'abilityActivated' ||
    'abilityTriggered' ||
    'lifeTriggerActivated' => (RealmIcons.sparkle, 'Ability', .ability),
    'search' || 'searchResolved' => (RealmIcons.search, 'Search', .ability),
    'move' => (RealmIcons.arrowsLeftRight, 'Move', .neutral),
    'state' => (RealmIcons.sparkle, 'Change', .ability),
    'gameOver' || 'matchEnded' => (RealmIcons.trophy, 'Result', .result),
    _ => (RealmIcons.receipt, rawKey.isEmpty ? 'Event' : rawKey, .neutral),
  };
}
