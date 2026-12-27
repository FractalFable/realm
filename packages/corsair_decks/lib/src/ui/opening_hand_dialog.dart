import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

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
  final int triggerCount = 0,
  final int nonCounterCount = 0,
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
  var triggers = 0;
  var nonCounters = 0;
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
    if (card.triggerText.trim().isNotEmpty) triggers++;
    if (card.counter == 0) nonCounters++;
  }
  return OpeningHandStats(
    playableAt1: p1,
    playableAt2: p2,
    averageCost: costed == 0 ? 0 : costSum / costed,
    totalCounter: counter,
    cardCount: drawnCardIds.length,
    triggerCount: triggers,
    nonCounterCount: nonCounters,
  );
}

/// Opens the goldfish Opening Hand Simulator dialog for the current draft deck.
Future<void> showOpeningHandDialog(
  BuildContext context, {
  required CardCatalog catalog,
  required List<DeckEntry> entries,
  required String deckName,
  int initialSeed = defaultOpeningHandSeed,
}) => showRealmDialog<void>(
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
  int? _selectedIndex;

  GameWords get words => widget.catalog.words;

  int get _handSize => widget.catalog.rules.openingHand;

  @override
  void initState() {
    super.initState();
    _expanded = expandMainDeckEntries(widget.entries);
    _applySeed(widget.initialSeed, 0);
  }

  void _applySeed(int seed, int mulligans) {
    _seed = seed;
    _mulligans = mulligans;
    _selectedIndex = null;
    _shuffled = shuffleDeckWithSeed(_expanded, seed);
    _drawnCount = math.min(_handSize, _shuffled.length);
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
    final RealmStyle(colors: cs, texts: tt) = RealmStyle.of(context);
    final drawn = _shuffled.take(_drawnCount).toList(growable: false);
    final s = computeOpeningHandStats(drawn, widget.catalog);
    final name = widget.deckName.trim();
    final hasCards = _shuffled.isNotEmpty;
    final canDraw = _drawnCount < _shuffled.length;
    final label = name.isEmpty ? 'Untitled Deck' : name;
    final selectedIndex =
        _selectedIndex != null && _selectedIndex! < drawn.length
        ? _selectedIndex
        : null;

    return RealmDialog(
      key: const ValueKey('corsair_decks_hand_dialog'),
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
              style: tt.small.copyWith(color: cs.inkSoft),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (k, t, tone) in [
                  (
                    'playable_1',
                    '1 ${words.energy}: ${s.playableAt1}',
                    RealmTone.calm,
                  ),
                  (
                    'playable_2',
                    '2 ${words.energy}: ${s.playableAt2}',
                    RealmTone.calm,
                  ),
                  (
                    'avg_cost',
                    'Avg Cost: ${s.averageCost.toStringAsFixed(1)}',
                    RealmTone.calm,
                  ),
                  (
                    'counter',
                    'Total ${words.counter}: +${s.totalCounter}',
                    RealmTone.calm,
                  ),
                  (
                    'triggers',
                    '${words.triggers}: ${s.triggerCount}',
                    RealmTone.calm,
                  ),
                  (
                    'no_counter',
                    'No ${words.counter}: ${s.nonCounterCount}',
                    s.nonCounterCount >= 3
                        ? RealmTone.attention
                        : RealmTone.calm,
                  ),
                ])
                  Semantics(
                    identifier: 'corsair_decks_hand_stat_$k',
                    child: RealmTag(
                      key: ValueKey('corsair_decks_hand_stat_$k'),
                      tone: tone,
                      child: Text(t),
                    ),
                  ),
              ],
            ),
            if (!hasCards)
              Text(
                'Add cards to your main deck to simulate an opening hand.',
                key: const ValueKey('corsair_decks_hand_empty'),
                style: tt.body.copyWith(color: cs.inkSoft),
              )
            else ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < drawn.length; i++)
                    _card(cs, tt, i, drawn[i], selectedIndex == i),
                ],
              ),
              if (selectedIndex != null)
                _selectedDetail(cs, tt, drawn[selectedIndex]),
            ],
          ],
        ),
      ),
      actions: [
        for (final (id, text, cb, style) in [
          if (widget.catalog.rules.canMulligan)
            ('mulligan', 'Mulligan', hasCards ? _mulligan : null, 0),
          ('draw', 'Draw Card', canDraw ? _draw : null, 1),
          ('new_seed', 'New Seed', hasCards ? _newSeed : null, 2),
          ('close', 'Close', () => Navigator.of(context).pop(), 2),
        ])
          Semantics(
            identifier: 'corsair_decks_hand_${id}_button',
            child: switch (style) {
              0 => RealmButton.outline(
                key: ValueKey('corsair_decks_hand_${id}_button'),
                onPressed: cb,
                child: Text(text),
              ),
              1 => RealmButton.soft(
                key: ValueKey('corsair_decks_hand_${id}_button'),
                onPressed: cb,
                child: Text(text),
              ),
              _ => RealmButton.quiet(
                key: ValueKey('corsair_decks_hand_${id}_button'),
                onPressed: cb,
                child: Text(text),
              ),
            },
          ),
      ],
    );
  }

  Widget _card(
    RealmColors cs,
    RealmTexts tt,
    int i,
    String id,
    bool isSelected,
  ) {
    final c = widget.catalog[id];
    final drawTag = i >= _handSize ? ' • Draw #${i - _handSize + 1}' : '';
    final meta = c == null
        ? '$id$drawTag'
        : '${c.id} • ${words.cardType(c.type)}$drawTag';
    final statsParts = [
      if (c?.cost case final cost?) 'Cost $cost' else 'Cost —',
      if (c?.power case final power?) '$power',
      if ((c?.counter ?? 0) > 0) '+${c!.counter}',
    ];
    final badges = [
      if (c != null)
        for (final kw in c.keywords) words.keyword(kw),
      if (c != null && c.triggerText.trim().isNotEmpty) words.trigger,
    ];
    return Semantics(
      identifier: 'corsair_decks_hand_card_$i',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isSelected ? cs.raised : cs.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? cs.brand : cs.line,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: RealmPressable(
          key: ValueKey('corsair_decks_hand_card_$i'),
          selected: isSelected,
          corners: BorderRadius.circular(9),
          onPressed: () =>
              setState(() => _selectedIndex = isSelected ? null : i),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 136,
              maxWidth: 162,
              minHeight: 48,
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .start,
                spacing: 2,
                children: [
                  Row(
                    spacing: 4,
                    children: [
                      if (c != null)
                        for (final color in c.colors)
                          CardColorDot(color: color, size: 10),
                      if (c != null && c.colors.isNotEmpty)
                        const SizedBox(width: 2),
                      Expanded(
                        child: Text(
                          c?.name ?? id,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: tt.label,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: tt.tiny.copyWith(color: cs.inkSoft),
                  ),
                  Text(
                    statsParts.join(' • '),
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: tt.small,
                  ),
                  if (badges.isNotEmpty)
                    Text(
                      badges.join(' · '),
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: tt.tiny.copyWith(color: cs.brand),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _selectedDetail(RealmColors cs, RealmTexts tt, String id) {
    final c = widget.catalog[id];
    final effect = c?.effectText.trim() ?? '';
    final trigger = c?.triggerText.trim() ?? '';
    final statParts = [
      if (c?.cost case final cost?) 'Cost $cost',
      if (c?.power case final power?) 'Power $power',
      if ((c?.counter ?? 0) > 0) '${words.counter} +${c!.counter}',
      if (c != null)
        for (final kw in c.keywords) words.keyword(kw),
    ];

    return Semantics(
      identifier: 'corsair_decks_hand_selected_detail',
      container: true,
      child: Container(
        key: const ValueKey('corsair_decks_hand_selected_detail'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cs.sunken,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: cs.line),
        ),
        child: RealmSelectionArea(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: 6,
            children: [
              Row(
                spacing: 6,
                children: [
                  if (c != null)
                    for (final color in c.colors)
                      CardColorDot(color: color, size: 10),
                  Expanded(child: Text(c?.name ?? id, style: tt.name)),
                  Semantics(
                    identifier: 'corsair_decks_hand_detail_close',
                    child: RealmIconButton(
                      key: const ValueKey('corsair_decks_hand_detail_close'),
                      tooltip: 'Hide card details',
                      icon: const Icon(RealmIcons.close),
                      onPressed: () => setState(() => _selectedIndex = null),
                    ),
                  ),
                ],
              ),
              if (c == null)
                Text(
                  '$id • Card definition not found in active catalog.',
                  style: tt.small.copyWith(color: cs.inkSoft),
                )
              else ...[
                Text(
                  '$id • ${words.cardType(c.type)} • '
                  '${c.colors.map(cardColorLabel).join(' / ')}'
                  '${c.traits.isEmpty ? '' : ' • ${c.traits.join(' / ')}'}',
                  style: tt.small.copyWith(color: cs.inkSoft),
                ),
                if (statParts.isNotEmpty)
                  Text(statParts.join(' • '), style: tt.small),
                if (effect.isNotEmpty) Text(effect, style: tt.body),
                if (trigger.isNotEmpty)
                  Text(
                    '${words.trigger}: $trigger',
                    style: tt.small.copyWith(
                      color: cs.brand,
                      fontWeight: .w600,
                    ),
                  ),
                if (effect.isEmpty && trigger.isEmpty)
                  Text(
                    'No effect text.',
                    style: tt.small.copyWith(color: cs.inkSoft),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
