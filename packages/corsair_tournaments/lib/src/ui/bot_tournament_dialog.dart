import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'create_tournament_dialog.dart';
import 'tournament_parts.dart';

/// What the player wants from a tournament against bots.
@immutable
class const BotTournamentDraft({
  required final int players,

  /// How many play the bracket, 0 for none, or `null` for the usual number.
  required final int? bracketSize,
  required final BotDifficulty difficulty,
});

/// Asks for all that a tournament against bots needs, apart from the deck.
Future<BotTournamentDraft?> showBotTournamentDialog(BuildContext context) =>
    showRealmDialog(
      context: context,
      builder: (_) => const _BotTournamentDialog(),
    );

class const _BotTournamentDialog() extends StatefulWidget {
  @override
  State<_BotTournamentDialog> createState() => _BotTournamentDialogState();
}

class _BotTournamentDialogState extends State<_BotTournamentDialog> {
  int _players = 8;
  int? _bracketSize;
  BotDifficulty _difficulty = .planning;

  @override
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_bot_tournament_dialog'),
    maxWidth: 520,
    fillsWidth: true,
    title: const Text('Tournament Against Bots'),
    content: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 16,
      children: [
        Choices(
          title: 'Players, with you',
          name: 'corsair_bot_tournament_players',
          choices: [
            for (final size in BotTournamentRules.sizes)
              (size, '$size', '$size'),
          ],
          chosen: _players,
          onChosen: (players) => setState(() {
            _players = players;
            if ((_bracketSize ?? 0) > players) {
              _bracketSize = null;
            }
          }),
        ),
        Choices(
          title: 'Bracket at the end',
          name: 'corsair_bot_tournament_bracket',
          choices: bracketChoices(players: _players),
          chosen: _bracketSize,
          onChosen: (size) => setState(() => _bracketSize = size),
          text: formatText(_players, _bracketSize),
        ),
        Choices(
          title: 'Bots',
          name: 'corsair_bot_tournament_difficulty',
          choices: [
            for (final difficulty in BotDifficulty.values)
              (difficulty, difficulty.name, soloDifficultyLabel(difficulty)),
          ],
          chosen: _difficulty,
          onChosen: (difficulty) => setState(() => _difficulty = difficulty),
          text: soloDifficultyDescription(_difficulty),
        ),
      ],
    ),
    actions: [
      NamedButton(
        name: 'corsair_bot_tournament_cancel',
        label: 'Cancel',
        kind: RealmButton.quiet,
        onPressed: () => Navigator.of(context).pop(),
      ),
      NamedButton(
        name: 'corsair_bot_tournament_confirm',
        label: 'Choose a Deck',
        kind: RealmButton.new,
        onPressed: () => Navigator.of(context).pop(
          BotTournamentDraft(
            players: _players,
            bracketSize: _bracketSize,
            difficulty: _difficulty,
          ),
        ),
      ),
    ],
  );
}
