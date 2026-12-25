import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:material_ui/material_ui.dart';

import 'deck_color_visuals.dart';

/// Default deterministic seed used when opening the hand simulator.
const int defaultOpeningHandSeed = 1337;

/// Opening hand draw metrics derived from the cards currently drawn.
@immutable
final class const OpeningHandStats({
  required final int playableAt1,
  required final int playableAt2,
  required final double averageCost,
  required final int totalCounter,
  required final int cardCount,
});

/// Expands deck [entries] into individual card IDs in deterministic order.
List<String> expandMainDeckEntries(List<DeckEntry> entries) => [
  for (final e in entries)
    for (var i = 0; i < e.count; i++) e.cardId.trim().toUpperCase(),
];

/// Deterministically shuffles [cardIds] using [SeededRng].
List<String> shuffleDeckWithSeed(List<String> cardIds, int seed) =>
    SeededRng(seed).shuffle(cardIds).$1;

/// Computes quick playability, cost, and counter stats for [drawnCardIds].
OpeningHandStats computeOpeningHandStats(
  List<String> drawnCardIds,
  CardCatalog catalog,
) {
  var p1 = 0;
  var p2 = 0;
  var costSum = 0;
  var costed = 0;
  var counter = 0;
  for (final id in drawnCardIds) {
    final card = catalog[id];
    if (card == null) continue;
    if (card.cost case final cost?) {
      costSum += cost;
      costed++;
      if (cost <= 1) p1++;
      if (cost <= 2) p2++;
    }
    counter += card.counter;
  }
  return OpeningHandStats(
    playableAt1: p1,
    playableAt2: p2,
    averageCost: costed == 0 ? 0 : costSum / costed,
    totalCounter: counter,
    cardCount: drawnCardIds.length,
  );
}

/// Opens the goldfish Opening Hand Simulator dialog for the current draft deck.
Future<void> showOpeningHandDialog(
  BuildContext context, {
  required CardCatalog catalog,
  required List<DeckEntry> entries,
  required String deckName,
  int initialSeed = defaultOpeningHandSeed,
}) => showDialog<void>(
  context: context,
  builder: (_) => OpeningHandDialog(
    catalog: catalog,
    entries: entries,
    deckName: deckName,
    initialSeed: initialSeed,
  ),
);

/// Deterministic opening-hand and draw simulator backed by [SeededRng].
class OpeningHandDialog extends StatefulWidget {
  const OpeningHandDialog({
    required this.catalog,
    required this.entries,
    required this.deckName,
    super.key,
    this.initialSeed = defaultOpeningHandSeed,
  });

  final CardCatalog catalog;
  final List<DeckEntry> entries;
  final String deckName;
  final int initialSeed;

  @override
  State<OpeningHandDialog> createState() => _OpeningHandDialogState();
}

class _OpeningHandDialogState extends State<OpeningHandDialog> {
  late int _seed;
  late List<String> _expanded;
  late List<String> _shuffled;
  int _drawnCount = 0;
  int _mulligans = 0;

  @override
  void initState() {
    super.initState();
    _expanded = expandMainDeckEntries(widget.entries);
    _applySeed(widget.initialSeed, 0);
  }

  void _applySeed(int seed, int mulligans) {
    _seed = seed;
    _mulligans = mulligans;
    _shuffled = shuffleDeckWithSeed(_expanded, seed);
    _drawnCount = math.min(5, _shuffled.length);
  }

  void _mulligan() => setState(
    () => _applySeed(SeededRng(_seed).nextUint32().$1, _mulligans + 1),
  );

  void _newSeed() => setState(
    () => _applySeed(SeededRng(_seed ^ 0x9E3779B9).nextUint32().$1, 0),
  );

  void _draw() {
    if (_drawnCount < _shuffled.length) setState(() => _drawnCount++);
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData(colorScheme: cs, textTheme: tt) = Theme.of(context);
    final drawn = _shuffled.take(_drawnCount).toList(growable: false);
    final s = computeOpeningHandStats(drawn, widget.catalog);
    final name = widget.deckName.trim();
    final hasCards = _shuffled.isNotEmpty;
    final canDraw = _drawnCount < _shuffled.length;
    final label = name.isEmpty ? 'Untitled Deck' : name;

    return AlertDialog(
      key: const ValueKey('corsair_decks_hand_dialog'),
      scrollable: true,
      title: const Text('Opening Hand Simulator'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Text(
              '$label • Drawn: $_drawnCount/${_shuffled.length} • Seed: $_seed • Mulligans: $_mulligans',
              key: const ValueKey('corsair_decks_hand_meta'),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (k, t) in [
                  ('playable_1', '1 Energy: ${s.playableAt1}'),
                  ('playable_2', '2 Energy: ${s.playableAt2}'),
                  ('avg_cost', 'Avg Cost: ${s.averageCost.toStringAsFixed(1)}'),
                  ('counter', 'Total Counter: +${s.totalCounter}'),
                ])
                  Semantics(
                    identifier: 'corsair_decks_hand_stat_$k',
                    child: Chip(
                      key: ValueKey('corsair_decks_hand_stat_$k'),
                      label: Text(t),
                      visualDensity: .compact,
                    ),
                  ),
              ],
            ),
            if (!hasCards)
              Text(
                'Add cards to your main deck to simulate an opening hand.',
                key: const ValueKey('corsair_decks_hand_empty'),
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < drawn.length; i++)
                    _card(cs, tt, i, drawn[i]),
                ],
              ),
          ],
        ),
      ),
      actions: [
        for (final (id, text, cb, style) in [
          ('mulligan', 'Mulligan', hasCards ? _mulligan : null, 0),
          ('draw', 'Draw Card', canDraw ? _draw : null, 1),
          ('new_seed', 'New Seed', hasCards ? _newSeed : null, 2),
          ('close', 'Close', () => Navigator.of(context).pop(), 2),
        ])
          Semantics(
            identifier: 'corsair_decks_hand_${id}_button',
            child: switch (style) {
              0 => OutlinedButton(
                key: ValueKey('corsair_decks_hand_${id}_button'),
                onPressed: cb,
                child: Text(text),
              ),
              1 => FilledButton.tonal(
                key: ValueKey('corsair_decks_hand_${id}_button'),
                onPressed: cb,
                child: Text(text),
              ),
              _ => TextButton(
                key: ValueKey('corsair_decks_hand_${id}_button'),
                onPressed: cb,
                child: Text(text),
              ),
            },
          ),
      ],
    );
  }

  Widget _card(ColorScheme cs, TextTheme tt, int i, String id) {
    final c = widget.catalog[id];
    final cost = c?.cost == null ? 'Cost —' : 'Cost ${c!.cost}';
    return Container(
      key: ValueKey('corsair_decks_hand_card_$i'),
      constraints: const BoxConstraints(minWidth: 136, maxWidth: 162),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 2,
        children: [
          Row(
            spacing: 6,
            children: [
              if (c != null && c.colors.isNotEmpty)
                CardColorDot(color: c.colors.first, size: 10),
              Expanded(
                child: Text(
                  c?.name ?? id,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: tt.labelLarge,
                ),
              ),
            ],
          ),
          Text(id, style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
          Text('$cost • +${c?.counter ?? 0}', style: tt.bodySmall),
        ],
      ),
    );
  }
}
