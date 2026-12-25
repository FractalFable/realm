import 'package:corsair_core/corsair_core.dart';
import 'package:material_ui/material_ui.dart';

/// User choices collected by [showSoloSetupDialog].
@immutable
class const SoloSetupDraft({
  required final DeckList opponentDeck,
  required final BotDifficulty difficulty,
});

/// Returns built-in opponent decks (all 6 EX01 starters plus EX02 Tidebreak),
/// filtered to decks legal in [catalog] when provided.
List<DeckList> builtInSoloOpponentDecks({CardCatalog? catalog}) {
  final decks = [
    for (final color in CardColor.values) buildStarterDeck(color),
    buildEx02StarterDeck(),
  ];
  if (catalog == null) {
    return decks;
  }
  final legal = [
    for (final deck in decks)
      if (validateDeck(deck, catalog).isEmpty) deck,
  ];
  return legal;
}

/// Opens the modal dialog for picking solo bot difficulty and opponent deck.
Future<SoloSetupDraft?> showSoloSetupDialog(
  BuildContext context, {
  CardCatalog? catalog,
  DeckList? initialOpponentDeck,
  BotDifficulty initialDifficulty = .standard,
}) => showDialog<SoloSetupDraft>(
  context: context,
  builder: (_) => _SoloSetupDialog(
    catalog: catalog,
    initialOpponentDeck: initialOpponentDeck,
    initialDifficulty: initialDifficulty,
  ),
);

class _SoloSetupDialog extends StatefulWidget {
  const _SoloSetupDialog({
    this.catalog,
    this.initialOpponentDeck,
    this.initialDifficulty = .standard,
  });

  final CardCatalog? catalog;
  final DeckList? initialOpponentDeck;
  final BotDifficulty initialDifficulty;

  @override
  State<_SoloSetupDialog> createState() => _SoloSetupDialogState();
}

class _SoloSetupDialogState extends State<_SoloSetupDialog> {
  late final List<DeckList> _opponentDecks = builtInSoloOpponentDecks(
    catalog: widget.catalog,
  );
  late BotDifficulty _difficulty = widget.initialDifficulty;
  late String? _opponentLeaderId = _resolveInitialLeaderId();

  String? _resolveInitialLeaderId() {
    if (_opponentDecks.isEmpty) {
      return null;
    }
    final initial = widget.initialOpponentDeck?.leaderId;
    if (initial != null && _opponentDecks.any((d) => d.leaderId == initial)) {
      return initial;
    }
    final blue = buildStarterDeck(.blue).leaderId;
    if (_opponentDecks.any((d) => d.leaderId == blue)) {
      return blue;
    }
    return _opponentDecks.first.leaderId;
  }

  void _submit() {
    if (_opponentDecks.isEmpty) {
      return;
    }
    final selected = _opponentDecks.firstWhere(
      (deck) => deck.leaderId == _opponentLeaderId,
      orElse: () => _opponentDecks.first,
    );
    Navigator.of(context)
        .pop(SoloSetupDraft(opponentDeck: selected, difficulty: _difficulty));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasOpponentDecks = _opponentDecks.isNotEmpty;
    return AlertDialog(
      key: const ValueKey('corsair_solo_setup_dialog'),
      scrollable: true,
      title: const Text('Solo Setup'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          Column(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Text('Bot Difficulty', style: theme.textTheme.labelLarge),
              Wrap(
                key: const ValueKey('corsair_solo_setup_difficulty'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final difficulty in BotDifficulty.values)
                    Semantics(
                      identifier:
                          'corsair_solo_setup_difficulty_${difficulty.name}',
                      child: ChoiceChip(
                        key: ValueKey(
                          'corsair_solo_setup_difficulty_${difficulty.name}',
                        ),
                        label: Text(soloDifficultyLabel(difficulty)),
                        selected: _difficulty == difficulty,
                        onSelected: (_) =>
                            setState(() => _difficulty = difficulty),
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (!hasOpponentDecks)
            Text(
              'No built-in opponent decks are legal for the active card '
              'catalog.',
              key: const ValueKey('corsair_solo_setup_no_decks'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            )
          else
            Semantics(
              identifier: 'corsair_solo_setup_opponent_deck',
              label: 'Opponent deck',
              child: DropdownButtonFormField<String>(
                key: const ValueKey('corsair_solo_setup_opponent_deck'),
                initialValue: _opponentLeaderId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Opponent Deck',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final deck in _opponentDecks)
                    DropdownMenuItem<String>(
                      value: deck.leaderId,
                      child: Text(
                        '${deck.name} (${deck.leaderId})',
                        overflow: .ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _opponentLeaderId = value);
                  }
                },
              ),
            ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_solo_setup_cancel_button',
          child: TextButton(
            key: const ValueKey('corsair_solo_setup_cancel_button'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
        Semantics(
          identifier: 'corsair_solo_setup_start_button',
          child: FilledButton(
            key: const ValueKey('corsair_solo_setup_start_button'),
            onPressed: hasOpponentDecks ? _submit : null,
            child: const Text('Start Match'),
          ),
        ),
      ],
    );
  }
}

/// Human-readable display label for a [BotDifficulty] tier.
String soloDifficultyLabel(BotDifficulty difficulty) => switch (difficulty) {
  .novice => 'Novice',
  .standard => 'Standard',
  .tactical => 'Tactical',
};
