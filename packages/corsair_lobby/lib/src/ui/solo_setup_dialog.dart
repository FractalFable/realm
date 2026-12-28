import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// User choices collected by [showSoloSetupDialog].
@immutable
class const SoloSetupDraft({
  required final DeckList opponentDeck,
  required final BotDifficulty difficulty,

  /// Always [BotStyle.balanced] for a bot that has no styles.
  final BotStyle style = .balanced,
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
    leaderName: leader?.nameWithId,
    leaderLife: leader?.life,
    leaderPower: leader?.power,
    leaderColors: List.unmodifiable(leaderColors),
    leaderTraits: List.unmodifiable(leader?.traits ?? const []),
    leaderEffectText: leader?.effectText.trim() ?? '',
    keywords: List.unmodifiable(keywords),
  );
}

/// The decks that the bot can play: the player's [ownDecks], then the starter
/// decks of [catalog], or else all built-in ones. Only those that are legal in
/// [catalog]. The list of the player's decks also holds the starter decks as they
/// come, so one that is unchanged is there once, as a starter deck.
List<DeckList> soloOpponentDecks({
  CardCatalog? catalog,
  List<DeckList> ownDecks = const [],
}) {
  final starters = [
    for (final starter in catalog?.starterDecks ?? builtInStarterDecks)
      starter.deck,
  ];
  return [
    for (final deck in [
      ...ownDecks.where((own) => !starters.any((d) => isSameDeck(own, d))),
      ...starters,
    ])
      if (catalog == null || validateDeck(deck, catalog).isEmpty) deck,
  ];
}

/// What [deck] is called in a list. Those of [ownDecks] are marked, because a
/// changed starter deck can keep its name.
String soloDeckLabel(DeckList deck, List<DeckList> ownDecks) => [
  '${deck.name} (${deck.leaderId})',
  if (ownDecks.contains(deck)) 'Your deck',
].join(' • ');

/// What the two sides of a match are called at the table: by their decks, with a
/// number where those look the same.
(String, String) soloSideNames(DeckList first, DeckList second) {
  final (a, b) = (
    soloDeckLabel(first, const []),
    soloDeckLabel(second, const []),
  );
  return a == b ? ('$a #1', '$b #2') : (a, b);
}

/// Two of [decks] to begin with: [preferred] if it is one of them, and one that
/// fits against it. `null` if there is none.
(DeckList, DeckList)? soloDeckPair(
  List<DeckList> decks, {
  required CardCatalog catalog,
  DeckList? preferred,
}) {
  DeckList? known(DeckList? deck) => deck == null
      ? null
      : decks.where((other) => isSameDeck(other, deck)).firstOrNull;
  final first = known(preferred) ?? decks.firstOrNull;
  if (first == null) return null;
  final second =
      known(catalog.opponentDeck(against: first)) ??
      decks.where((deck) => deck != first).firstOrNull ??
      first;
  return (first, second);
}

/// Whether [a] and [b] have the same name, Leader, and cards.
bool isSameDeck(DeckList a, DeckList b) =>
    a.name == b.name &&
    a.leaderId == b.leaderId &&
    mapEquals(_copiesIn(a), _copiesIn(b));

Map<String, int> _copiesIn(DeckList deck) {
  final copies = <String, int>{};
  for (final DeckEntry(:cardId, :count) in deck.mainDeck) {
    copies[cardId] = (copies[cardId] ?? 0) + count;
  }
  return copies;
}

/// Opens the modal dialog for picking solo bot difficulty and opponent deck.
/// The bot can also play the player's [ownDecks].
Future<SoloSetupDraft?> showSoloSetupDialog(
  BuildContext context, {
  CardCatalog? catalog,
  List<DeckList> ownDecks = const [],
  DeckList? initialOpponentDeck,
  BotDifficulty initialDifficulty = .standard,
}) => showRealmDialog<SoloSetupDraft>(
  context: context,
  builder: (_) => _SoloSetupDialog(
    catalog: catalog,
    ownDecks: ownDecks,
    initialOpponentDeck: initialOpponentDeck,
    initialDifficulty: initialDifficulty,
  ),
);

class _SoloSetupDialog extends StatefulWidget {
  const _SoloSetupDialog({
    this.catalog,
    this.ownDecks = const [],
    this.initialOpponentDeck,
    this.initialDifficulty = .standard,
  });

  final CardCatalog? catalog;
  final List<DeckList> ownDecks;
  final DeckList? initialOpponentDeck;
  final BotDifficulty initialDifficulty;

  @override
  State<_SoloSetupDialog> createState() => _SoloSetupDialogState();
}

class _SoloSetupDialogState extends State<_SoloSetupDialog> {
  late final CardCatalog _previewCatalog =
      widget.catalog ?? buildDefaultCorsairCatalog();
  late final List<DeckList> _opponentDecks = soloOpponentDecks(
    catalog: widget.catalog,
    ownDecks: widget.ownDecks,
  );
  late BotDifficulty _difficulty = widget.initialDifficulty;
  BotStyle _style = .balanced;

  /// One of [_opponentDecks], of which several can have the same Leader.
  late DeckList? _selectedDeck = _initialDeck();

  DeckList? _initialDeck() {
    final initial = widget.initialOpponentDeck;
    return _opponentDecks
            .where((deck) => initial != null && isSameDeck(deck, initial))
            .firstOrNull ??
        _opponentDecks
            .where((deck) => deck.leaderId == initial?.leaderId)
            .firstOrNull ??
        _previewCatalog.opponentDeck() ??
        _opponentDecks.firstOrNull;
  }

  void _submit() {
    final selected = _selectedDeck;
    if (selected == null) {
      return;
    }
    Navigator.of(context).pop(
      SoloSetupDraft(
        opponentDeck: selected,
        difficulty: _difficulty,
        style: _difficulty == .planning ? _style : .balanced,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final selectedDeck = _selectedDeck;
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
          if (_difficulty == .planning)
            Column(
              crossAxisAlignment: .start,
              spacing: 8,
              children: [
                Text('Play Style', style: texts.label),
                Wrap(
                  key: const ValueKey('corsair_solo_setup_style'),
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final style in BotStyle.values)
                      Semantics(
                        identifier: 'corsair_solo_setup_style_${style.name}',
                        child: RealmChip(
                          key: ValueKey(
                            'corsair_solo_setup_style_${style.name}',
                          ),
                          selected: _style == style,
                          onSelected: (_) => setState(() => _style = style),
                          child: Text(soloStyleLabel(style)),
                        ),
                      ),
                  ],
                ),
                Text(
                  soloStyleDescription(_style, _previewCatalog.words),
                  key: const ValueKey('corsair_solo_setup_style_hint'),
                  style: texts.small.copyWith(color: colors.inkSoft),
                ),
              ],
            ),
          if (!hasOpponentDecks)
            Text(
              'No opponent decks are legal for the active card catalog.',
              key: const ValueKey('corsair_solo_setup_no_decks'),
              style: texts.body.copyWith(color: colors.danger),
            )
          else ...[
            Semantics(
              identifier: 'corsair_solo_setup_opponent_deck',
              child: RealmSelect(
                key: const ValueKey('corsair_solo_setup_opponent_deck'),
                label: 'Opponent Deck',
                value: selectedDeck,
                options: [
                  for (final deck in _opponentDecks)
                    RealmOption(
                      value: deck,
                      child: Text(soloDeckLabel(deck, widget.ownDecks)),
                    ),
                ],
                onChanged: (value) => setState(() => _selectedDeck = value),
              ),
            ),
            _OpponentDeckPreview(
              words: _previewCatalog.words,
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
  const _OpponentDeckPreview({required this.summary, required this.words});

  final SoloOpponentSummary summary;
  final GameWords words;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final subtitle = summary.leaderTraits.isEmpty
        ? summary.leaderId
        : '${summary.leaderId} • ${summary.leaderTraits.join(' / ')}';
    final compositionParts = [
      '${summary.mainDeckCount} cards',
      words.countOf(summary.characterCount, .character),
      if (summary.eventCount > 0) words.countOf(summary.eventCount, .event),
      if (summary.stageCount > 0) words.countOf(summary.stageCount, .stage),
      if (summary.counterCardCount > 0)
        '${summary.counterCardCount} ${words.counter} cards',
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
                    child: Text('${words.life} $life'),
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
                  child: Text('${words.triggers} ${summary.triggerCount}'),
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
                '${summary.keywords.map(words.keyword).join(', ')}',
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
            color: soloColorAccent(color, brightness),
            shape: .circle,
          ),
        ),
      ),
    );
  }
}

/// The [color] of a card on a page that is as light as [brightness] says.
Color soloColorAccent(CardColor color, Brightness brightness) =>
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

/// Human-readable display label for a [BotDifficulty] tier.
String soloDifficultyLabel(BotDifficulty difficulty) => switch (difficulty) {
  .novice => 'Novice',
  .standard => 'Standard',
  .tactical => 'Tactical',
  .planning => 'Planning',
};

/// Concise gameplay description for a [BotDifficulty] tier.
String soloDifficultyDescription(BotDifficulty difficulty) =>
    switch (difficulty) {
      .novice =>
        'Forgiving: sometimes forgets to defend itself. '
            'Good for learning a new deck.',
      .standard => 'A fair match: attacks and defends sensibly.',
      .tactical => 'Hard: thinks a few moves ahead before it acts.',
      .planning =>
        'The strongest: tries out how its turn can go before it acts.',
    };

/// Human-readable display label for a [BotStyle].
String soloStyleLabel(BotStyle style) => switch (style) {
  .balanced => 'Balanced',
  .aggressive => 'Aggressive',
  .careful => 'Careful',
};

/// What a [BotStyle] looks like at the table, in the [words] of the game.
String soloStyleDescription(BotStyle style, GameWords words) => switch (style) {
  .balanced => 'Plays whatever wins most often.',
  .aggressive =>
    'Goes for your ${words.life} and rarely stops to defend itself.',
  .careful =>
    'Fights your ${words.characters} first and holds back its '
        '${words.keyword(.blocker)}s.',
};

/// What the bot is called at the table.
String soloBotName(BotDifficulty difficulty, BotStyle style) => switch ([
  if (difficulty != .standard) soloDifficultyLabel(difficulty),
  if (style != .balanced) soloStyleLabel(style),
]) {
  [] => 'Solo Bot',
  final parts => 'Solo Bot (${parts.join(', ')})',
};
