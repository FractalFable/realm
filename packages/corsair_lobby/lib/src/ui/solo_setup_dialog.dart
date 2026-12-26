import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// User choices collected by [showSoloSetupDialog].
@immutable
class const SoloSetupDraft({
  required final DeckList opponentDeck,
  required final BotDifficulty difficulty,
});

/// Precomputed Leader and main-deck summary for a solo opponent deck.
@immutable
final class const SoloOpponentSummary({
  /// Display name of the deck list.
  required final String deckName,

  /// Card ID of the deck's Leader card.
  required final String leaderId,

  /// Total card count declared in the main deck list.
  required final int mainDeckCount,

  /// Average Energy cost across resolved cards with a printed cost.
  required final double averageCost,

  /// Resolved main-deck Character card count.
  required final int characterCount,

  /// Resolved main-deck Event card count.
  required final int eventCount,

  /// Resolved main-deck Stage card count.
  required final int stageCount,

  /// Resolved main-deck cards with Life Trigger text or ability.
  required final int triggerCount,

  /// Resolved main-deck cards with counter value greater than zero.
  required final int counterCardCount,

  /// Leader display name when present in the catalog.
  final String? leaderName,

  /// Leader starting Life when present in the catalog.
  final int? leaderLife,

  /// Leader base Power when present in the catalog.
  final int? leaderPower,

  /// Leader colors in canonical [CardColor] order.
  final List<CardColor> leaderColors = const [],

  /// Leader trait tags when present in the catalog.
  final List<String> leaderTraits = const [],

  /// Leader printed effect text when present in the catalog.
  final String leaderEffectText = '',

  /// Distinct keywords across Leader and resolved main-deck cards, in canonical
  /// [CardKeyword] order.
  final List<CardKeyword> keywords = const [],
});

/// Builds a [SoloOpponentSummary] for [deck] using [catalog].
///
/// Missing catalog entries are skipped safely without throwing.
SoloOpponentSummary summarizeSoloOpponentDeck(
  DeckList deck,
  CardCatalog catalog,
) {
  final leader = catalog[deck.leaderId];
  final leaderColors = leader == null
      ? const <CardColor>[]
      : [
          for (final color in CardColor.values)
            if (leader.colors.contains(color)) color,
        ];
  final keywordSet = <CardKeyword>{...?leader?.keywords};

  var costSum = 0;
  var costedCount = 0;
  var characterCount = 0;
  var eventCount = 0;
  var stageCount = 0;
  var triggerCount = 0;
  var counterCardCount = 0;

  for (final entry in deck.mainDeck) {
    final card = catalog[entry.cardId];
    if (card == null) {
      continue;
    }
    if (card.cost case final cost?) {
      costSum += cost * entry.count;
      costedCount += entry.count;
    }
    switch (card.type) {
      case .character:
        characterCount += entry.count;
      case .event:
        eventCount += entry.count;
      case .stage:
        stageCount += entry.count;
      case .leader:
        break;
    }
    final hasTrigger =
        card.triggerText.trim().isNotEmpty ||
        card.abilities.any((ability) => ability.trigger == .lifeTrigger);
    if (hasTrigger) {
      triggerCount += entry.count;
    }
    if (card.counter > 0) {
      counterCardCount += entry.count;
    }
    keywordSet.addAll(card.keywords);
  }

  final keywords = [
    for (final keyword in CardKeyword.values)
      if (keywordSet.contains(keyword)) keyword,
  ];

  return SoloOpponentSummary(
    deckName: deck.name,
    leaderId: deck.leaderId,
    mainDeckCount: deck.mainDeckCount,
    averageCost: costedCount == 0 ? 0 : costSum / costedCount,
    characterCount: characterCount,
    eventCount: eventCount,
    stageCount: stageCount,
    triggerCount: triggerCount,
    counterCardCount: counterCardCount,
    leaderName: leader?.name,
    leaderLife: leader?.life,
    leaderPower: leader?.power,
    leaderColors: List.unmodifiable(leaderColors),
    leaderTraits: List.unmodifiable(leader?.traits ?? const []),
    leaderEffectText: leader?.effectText.trim() ?? '',
    keywords: List.unmodifiable(keywords),
  );
}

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
}) => showRealmDialog<SoloSetupDraft>(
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
  late final CardCatalog _previewCatalog =
      widget.catalog ?? buildDefaultCorsairCatalog();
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

  DeckList? _selectedDeck() {
    if (_opponentDecks.isEmpty) {
      return null;
    }
    return _opponentDecks.firstWhere(
      (deck) => deck.leaderId == _opponentLeaderId,
      orElse: () => _opponentDecks.first,
    );
  }

  void _submit() {
    final selected = _selectedDeck();
    if (selected == null) {
      return;
    }
    Navigator.of(context)
        .pop(SoloSetupDraft(opponentDeck: selected, difficulty: _difficulty));
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final selectedDeck = _selectedDeck();
    final hasOpponentDecks = selectedDeck != null;
    return RealmDialog(
      key: const ValueKey('corsair_solo_setup_dialog'),
      maxWidth: 480,
      fillsWidth: true,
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
              Text('Bot Difficulty', style: texts.label),
              Wrap(
                key: const ValueKey('corsair_solo_setup_difficulty'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final difficulty in BotDifficulty.values)
                    Semantics(
                      identifier:
                          'corsair_solo_setup_difficulty_${difficulty.name}',
                      child: RealmChip(
                        key: ValueKey(
                          'corsair_solo_setup_difficulty_${difficulty.name}',
                        ),
                        selected: _difficulty == difficulty,
                        onSelected: (_) =>
                            setState(() => _difficulty = difficulty),
                        child: Text(soloDifficultyLabel(difficulty)),
                      ),
                    ),
                ],
              ),
              Text(
                soloDifficultyDescription(_difficulty),
                key: const ValueKey('corsair_solo_setup_difficulty_hint'),
                style: texts.small.copyWith(color: colors.inkSoft),
              ),
            ],
          ),
          if (!hasOpponentDecks)
            Text(
              'No built-in opponent decks are legal for the active card '
              'catalog.',
              key: const ValueKey('corsair_solo_setup_no_decks'),
              style: texts.body.copyWith(color: colors.danger),
            )
          else ...[
            Semantics(
              identifier: 'corsair_solo_setup_opponent_deck',
              child: RealmSelect(
                key: const ValueKey('corsair_solo_setup_opponent_deck'),
                label: 'Opponent Deck',
                value: _opponentLeaderId,
                options: [
                  for (final deck in _opponentDecks)
                    RealmOption(
                      value: deck.leaderId,
                      child: Text('${deck.name} (${deck.leaderId})'),
                    ),
                ],
                onChanged: (value) => setState(() => _opponentLeaderId = value),
              ),
            ),
            _OpponentDeckPreview(
              summary: summarizeSoloOpponentDeck(selectedDeck, _previewCatalog),
            ),
          ],
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_solo_setup_cancel_button',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_solo_setup_cancel_button'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
        Semantics(
          identifier: 'corsair_solo_setup_start_button',
          child: RealmButton(
            key: const ValueKey('corsair_solo_setup_start_button'),
            onPressed: hasOpponentDecks ? _submit : null,
            child: const Text('Start Match'),
          ),
        ),
      ],
    );
  }
}

class _OpponentDeckPreview extends StatelessWidget {
  const _OpponentDeckPreview({required this.summary});

  final SoloOpponentSummary summary;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final subtitle = summary.leaderTraits.isEmpty
        ? summary.leaderId
        : '${summary.leaderId} • ${summary.leaderTraits.join(' / ')}';
    final compositionParts = [
      '${summary.mainDeckCount} cards',
      '${summary.characterCount} Characters',
      if (summary.eventCount > 0) '${summary.eventCount} Events',
      if (summary.stageCount > 0) '${summary.stageCount} Stages',
      if (summary.counterCardCount > 0)
        '${summary.counterCardCount} Counter cards',
    ];

    return DecoratedBox(
      key: const ValueKey('corsair_solo_setup_preview'),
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
              crossAxisAlignment: .start,
              spacing: 8,
              children: [
                if (summary.leaderColors.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Row(
                      mainAxisSize: .min,
                      spacing: 4,
                      children: [
                        for (final color in summary.leaderColors)
                          SoloColorDot(color: color),
                      ],
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    spacing: 2,
                    children: [
                      Text(
                        summary.leaderName ?? summary.deckName,
                        key: const ValueKey(
                          'corsair_solo_setup_preview_leader',
                        ),
                        style: texts.name,
                      ),
                      Text(
                        subtitle,
                        style: texts.small.copyWith(color: colors.inkSoft),
                      ),
                    ],
                  ),
                ),
                if (summary.leaderColors.isNotEmpty)
                  RealmTag(
                    key: const ValueKey('corsair_solo_setup_preview_colors'),
                    tone: .brand,
                    child: Text(
                      summary.leaderColors.map(soloColorLabel).join(' / '),
                    ),
                  ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (summary.leaderLife case final life?)
                  RealmTag(
                    key: const ValueKey('corsair_solo_setup_preview_life'),
                    child: Text('Life $life'),
                  ),
                if (summary.leaderPower case final power?)
                  RealmTag(
                    key: const ValueKey('corsair_solo_setup_preview_power'),
                    child: Text('Power $power'),
                  ),
                RealmTag(
                  key: const ValueKey('corsair_solo_setup_preview_avg_cost'),
                  child: Text(
                    'Avg Cost ${summary.averageCost.toStringAsFixed(1)}',
                  ),
                ),
                RealmTag(
                  key: const ValueKey('corsair_solo_setup_preview_triggers'),
                  child: Text('Triggers ${summary.triggerCount}'),
                ),
              ],
            ),
            Text(
              compositionParts.join(' • '),
              key: const ValueKey('corsair_solo_setup_preview_composition'),
              style: texts.small.copyWith(color: colors.inkSoft),
            ),
            if (summary.keywords.isNotEmpty)
              Text(
                'Keywords: '
                '${summary.keywords.map(_cardKeywordLabel).join(', ')}',
                key: const ValueKey('corsair_solo_setup_preview_keywords'),
                style: texts.small.copyWith(color: colors.inkSoft),
              ),
            if (summary.leaderEffectText.isNotEmpty)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.sunken,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    summary.leaderEffectText,
                    key: const ValueKey(
                      'corsair_solo_setup_preview_leader_effect',
                    ),
                    style: texts.small.copyWith(color: colors.ink),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A small dot in the [color] of a card.
class SoloColorDot extends StatelessWidget {
  /// Creates a [SoloColorDot].
  const SoloColorDot({required this.color, super.key});

  /// The color of the card.
  final CardColor color;

  @override
  Widget build(BuildContext context) {
    final brightness = RealmStyle.of(context).brightness;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 10,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _cardColorAccent(color, brightness),
            shape: .circle,
          ),
        ),
      ),
    );
  }
}

Color _cardColorAccent(CardColor color, Brightness brightness) =>
    switch ((color, brightness)) {
      (.red, .light) => const Color(0xFFC62828),
      (.red, .dark) => const Color(0xFFEF5350),
      (.green, .light) => const Color(0xFF2E7D32),
      (.green, .dark) => const Color(0xFF66BB6A),
      (.blue, .light) => const Color(0xFF1565C0),
      (.blue, .dark) => const Color(0xFF42A5F5),
      (.purple, .light) => const Color(0xFF6A1B9A),
      (.purple, .dark) => const Color(0xFFAB47BC),
      (.black, .light) => const Color(0xFF37474F),
      (.black, .dark) => const Color(0xFFB0BEC5),
      (.yellow, .light) => const Color(0xFFF9A825),
      (.yellow, .dark) => const Color(0xFFFFD54F),
    };

/// Human-readable display label for a [CardColor].
String soloColorLabel(CardColor color) => switch (color) {
  .red => 'Red',
  .green => 'Green',
  .blue => 'Blue',
  .purple => 'Purple',
  .black => 'Black',
  .yellow => 'Yellow',
};

String _cardKeywordLabel(CardKeyword keyword) => switch (keyword) {
  .rush => 'Rush',
  .blocker => 'Blocker',
  .doubleAttack => 'Double Attack',
  .banish => 'Banish',
  .evasive => 'Evasive',
  .steadfast => 'Steadfast',
};

/// Human-readable display label for a [BotDifficulty] tier.
String soloDifficultyLabel(BotDifficulty difficulty) => switch (difficulty) {
  .novice => 'Novice',
  .standard => 'Standard',
  .tactical => 'Tactical',
};

/// Concise gameplay description for a [BotDifficulty] tier.
String soloDifficultyDescription(BotDifficulty difficulty) =>
    switch (difficulty) {
      .novice =>
        'Forgiving: sometimes forgets to block or counter. '
            'Good for learning a new deck.',
      .standard =>
        'A fair match: makes sensible attacks, blocks, and counters.',
      .tactical => 'The strongest: thinks a few moves ahead before it acts.',
    };
