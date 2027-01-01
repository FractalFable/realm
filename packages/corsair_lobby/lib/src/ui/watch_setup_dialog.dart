import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'deck_picker_dialog.dart';
import 'play_card.dart';
import 'solo_setup_dialog.dart';

/// The two bots chosen in [showWatchSetupDialog].
@immutable
class const WatchSetupDraft({
  required final BotPlayer first,
  required final BotPlayer second,
}) {
  /// What the bots are called at the table.
  (String, String) get names => soloSideNames(first.deck, second.deck);
}

/// Lets the player choose two bots that play each other. Both can have any deck
/// that the bot can play ([soloOpponentDecks]). The first one begins with
/// [initialDeck].
Future<WatchSetupDraft?> showWatchSetupDialog(
  BuildContext context, {
  required CardCatalog catalog,
  List<DeckList> ownDecks = const [],
  DeckList? initialDeck,
  LobbyArtBuilder? art,
}) => showRealmDialog<WatchSetupDraft>(
  context: context,
  builder: (_) => _WatchSetupDialog(
    catalog: catalog,
    ownDecks: ownDecks,
    initialDeck: initialDeck,
    art: art,
  ),
);

class const _WatchSetupDialog({
  required final CardCatalog catalog,
  required final List<DeckList> ownDecks,
  required final DeckList? initialDeck,
  required final LobbyArtBuilder? art,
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
    final pair = soloDeckPair(
      _decks,
      catalog: widget.catalog,
      preferred: widget.initialDeck,
    );
    if (pair == null) return const [];
    final (first, second) = pair;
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
                art: widget.art,
                onChanged: (bot) => setState(() => _bots[index] = bot),
              ),
          ],
        ],
      ),
      actions: [
        NamedButton(
          name: 'corsair_watch_setup_cancel_button',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.of(context).pop(),
          label: 'Cancel',
        ),
        NamedButton(
          name: 'corsair_watch_setup_start_button',
          kind: RealmButton.new,
          onPressed: _bots.isEmpty ? null : _start,
          label: 'Start Watching',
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
  required final LobbyArtBuilder? art,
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
        decoration: RealmStyle.of(context)
            .plate(.card, color: colors.surface, line: colors.line),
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
                        CardColorDot(color: color),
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
              SetupDeckField(
                name: '${id}_deck',
                label: 'Deck',
                title: 'Deck of Bot $number',
                deck: deck,
                decks: decks,
                ownDecks: ownDecks,
                catalog: catalog,
                art: art,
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
