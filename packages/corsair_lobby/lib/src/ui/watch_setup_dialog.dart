import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'solo_setup_dialog.dart';

/// The two bots chosen in [showWatchSetupDialog].
@immutable
class const WatchSetupDraft({
  required final BotPlayer first,
  required final BotPlayer second,
}) {
  /// What the bots are called at the table: by their decks, with a number where
  /// those look the same.
  (String, String) get names {
    final (a, b) = (
      soloDeckLabel(first.deck, const []),
      soloDeckLabel(second.deck, const []),
    );
    return a == b ? ('$a #1', '$b #2') : (a, b);
  }
}

/// Lets the player choose two bots that play each other. Both can have any deck
/// that the bot can play ([soloOpponentDecks]). The first one begins with
/// [initialDeck].
Future<WatchSetupDraft?> showWatchSetupDialog(
  BuildContext context, {
  required CardCatalog catalog,
  List<DeckList> ownDecks = const [],
  DeckList? initialDeck,
}) => showRealmDialog<WatchSetupDraft>(
  context: context,
  builder: (_) => _WatchSetupDialog(
    catalog: catalog,
    ownDecks: ownDecks,
    initialDeck: initialDeck,
  ),
);

class const _WatchSetupDialog({
  required final CardCatalog catalog,
  required final List<DeckList> ownDecks,
  required final DeckList? initialDeck,
}) extends StatefulWidget {
  @override
  State<_WatchSetupDialog> createState() => _WatchSetupDialogState();
}

class _WatchSetupDialogState extends State<_WatchSetupDialog> {
  late final List<DeckList> _decks = soloOpponentDecks(
    catalog: widget.catalog,
    ownDecks: widget.ownDecks,
  );

  /// Empty if there is no deck to play.
  late final List<BotPlayer> _bots = _initialBots();

  List<BotPlayer> _initialBots() {
    DeckList? known(DeckList? deck) => deck == null
        ? null
        : _decks.where((other) => isSameDeck(other, deck)).firstOrNull;
    final first = known(widget.initialDeck) ?? _decks.firstOrNull;
    if (first == null) return const [];
    final second =
        known(widget.catalog.opponentDeck(against: first)) ??
        _decks.where((deck) => deck != first).firstOrNull ??
        first;
    // The strongest play makes the match worth watching.
    return [
      for (final deck in [first, second])
        BotPlayer(deck: deck, difficulty: .planning),
    ];
  }

  void _start() =>
      Navigator.of(context)
          .pop(WatchSetupDraft(first: _bots.first, second: _bots.last));

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return RealmDialog(
      key: const ValueKey('corsair_watch_setup_dialog'),
      maxWidth: 480,
      fillsWidth: true,
      title: const Text('Watch Bots'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          if (_bots.isEmpty)
            Text(
              'No decks are legal for the active card catalog.',
              key: const ValueKey('corsair_watch_setup_no_decks'),
              style: texts.body.copyWith(color: colors.danger),
            )
          else ...[
            Text(
              'Two bots play each other. You can pause at any time, and go back '
              'and forward by one step or one turn.',
              style: texts.small.copyWith(color: colors.inkSoft),
            ),
            for (final (index, bot) in _bots.indexed)
              _BotFields(
                number: index + 1,
                bot: bot,
                decks: _decks,
                ownDecks: widget.ownDecks,
                catalog: widget.catalog,
                onChanged: (bot) => setState(() => _bots[index] = bot),
              ),
          ],
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_watch_setup_cancel_button',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_watch_setup_cancel_button'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
        Semantics(
          identifier: 'corsair_watch_setup_start_button',
          child: RealmButton(
            key: const ValueKey('corsair_watch_setup_start_button'),
            onPressed: _bots.isEmpty ? null : _start,
            child: const Text('Start Watching'),
          ),
        ),
      ],
    );
  }
}

/// What one of the two bots plays, and how.
class const _BotFields({
  required final int number,
  required final BotPlayer bot,
  required final List<DeckList> decks,
  required final List<DeckList> ownDecks,
  required final CardCatalog catalog,
  required final ValueChanged<BotPlayer> onChanged,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final BotPlayer(:deck, :difficulty, :style) = bot;
    final leader = catalog[deck.leaderId];
    final id = 'corsair_watch_setup_${number == 1 ? 'first' : 'second'}';
    Widget select<T>(
      String name, {
      required String label,
      required T value,
      required List<(T, String)> options,
      required ValueChanged<T> onChanged,
    }) => Semantics(
      identifier: '${id}_$name',
      child: RealmSelect(
        key: ValueKey('${id}_$name'),
        label: label,
        value: value,
        options: [
          for (final (value, text) in options)
            RealmOption(value: value, child: Text(text)),
        ],
        onChanged: onChanged,
      ),
    );
    final level = select(
      'difficulty',
      label: 'Level',
      value: difficulty,
      options: [
        for (final level in BotDifficulty.values)
          (level, soloDifficultyLabel(level)),
      ],
      onChanged: (level) => onChanged(
        BotPlayer(
          deck: deck,
          difficulty: level,
          style: level == .planning ? style : .balanced,
        ),
      ),
    );
    return Semantics(
      container: true,
      label: 'Bot $number',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.line),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 10,
            children: [
              Row(
                spacing: 8,
                children: [
                  ExcludeSemantics(
                    child: Text('Bot $number', style: texts.name),
                  ),
                  if (leader != null) ...[
                    for (final color in CardColor.values)
                      if (leader.colors.contains(color))
                        SoloColorDot(color: color),
                    Expanded(
                      child: Text(
                        leader.nameWithId,
                        key: ValueKey('${id}_leader'),
                        style: texts.small.copyWith(color: colors.inkSoft),
                      ),
                    ),
                  ],
                ],
              ),
              select(
                'deck',
                label: 'Deck',
                value: deck,
                options: [
                  for (final deck in decks)
                    (deck, soloDeckLabel(deck, ownDecks)),
                ],
                onChanged: (deck) => onChanged(
                  BotPlayer(deck: deck, difficulty: difficulty, style: style),
                ),
              ),
              if (difficulty == .planning)
                Row(
                  crossAxisAlignment: .start,
                  spacing: 8,
                  children: [
                    Expanded(child: level),
                    Expanded(
                      child: select(
                        'style',
                        label: 'Play Style',
                        value: style,
                        options: [
                          for (final style in BotStyle.values)
                            (style, soloStyleLabel(style)),
                        ],
                        onChanged: (style) => onChanged(
                          BotPlayer(
                            deck: deck,
                            difficulty: difficulty,
                            style: style,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              else
                level,
            ],
          ),
        ),
      ),
    );
  }
}
