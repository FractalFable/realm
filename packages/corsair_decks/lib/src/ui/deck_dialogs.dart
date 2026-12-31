import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../deck_share_code.dart';
import '../new_deck_choices.dart';

const _maxVisibleTraits = 4;
const _maxVisibleIssues = 8;

final _deckLinePattern = RegExp(r'^(\d+)\s*[xX]\s*([A-Za-z0-9_-]+)$');

/// Detected format of text entered in the decklist import/export dialog.
enum DeckImportInputKind {
  /// Input is empty or contains only whitespace and comment lines.
  empty,

  /// Input contains `<count>x<cardId>` decklist lines.
  decklistText,

  /// Input is a valid versioned `CSR1.` share code.
  shareCode,

  /// Input begins with a `CSR<n>.` prefix but could not be decoded.
  invalidShareCode,
}

/// Live summary parsed from raw decklist text or a `CSR1.` share code.
@immutable
final class const DeckImportInputSummary({
  /// Detected input format.
  required final DeckImportInputKind kind,

  /// Sum of positive card counts parsed from entry lines.
  final int totalCards = 0,

  /// Number of valid positive `<count>x<cardId>` lines parsed.
  final int entryLines = 0,

  /// Number of non-comment lines that failed basic `<count>x<cardId>` parsing.
  final int invalidLines = 0,

  /// User-facing decode error when [kind] is
  /// [DeckImportInputKind.invalidShareCode].
  final String? errorMessage,
});

/// Filters [leaders] by optional case-insensitive [query] (matching name, ID,
/// traits, keyword labels, or effect text) and optional [color].
List<CardDefinition> filterLeaders(
  Iterable<CardDefinition> leaders, {
  String query = '',
  CardColor? color,
  GameWords words = const GameWords(),
}) {
  final needle = query.trim().toLowerCase();
  final filtered = [
    for (final card in leaders)
      if ((color == null || card.colors.contains(color)) &&
          (needle.isEmpty || _leaderMatchesQuery(card, needle, words)))
        card,
  ]..sort((a, b) => a.id.compareTo(b.id));
  return filtered;
}

bool _leaderMatchesQuery(CardDefinition card, String needle, GameWords words) {
  if (card.name.toLowerCase().contains(needle) ||
      card.id.toLowerCase().contains(needle) ||
      card.effectText.toLowerCase().contains(needle)) {
    return true;
  }
  for (final trait in card.traits) {
    if (trait.toLowerCase().contains(needle)) {
      return true;
    }
  }
  for (final keyword in card.keywords) {
    if (words.keyword(keyword).toLowerCase().contains(needle)) {
      return true;
    }
  }
  return false;
}

/// Summarizes [raw] decklist text or a `CSR1.` share code without catalog
/// lookups.
DeckImportInputSummary summarizeDeckImportInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return const DeckImportInputSummary(kind: .empty);
  }
  if (looksLikeDeckShareCode(trimmed)) {
    try {
      final decoded = decodeDeckShareCode(trimmed);
      final counts = _countDecklistLines(decoded);
      return DeckImportInputSummary(
        kind: .shareCode,
        totalCards: counts.totalCards,
        entryLines: counts.entryLines,
        invalidLines: counts.invalidLines,
      );
    } on FormatException catch (error) {
      return DeckImportInputSummary(
        kind: .invalidShareCode,
        errorMessage: error.message,
      );
    }
  }
  final counts = _countDecklistLines(raw);
  if (counts.entryLines == 0 && counts.invalidLines == 0) {
    return const DeckImportInputSummary(kind: .empty);
  }
  return DeckImportInputSummary(
    kind: .decklistText,
    totalCards: counts.totalCards,
    entryLines: counts.entryLines,
    invalidLines: counts.invalidLines,
  );
}

({int totalCards, int entryLines, int invalidLines}) _countDecklistLines(
  String text,
) {
  var totalCards = 0;
  var entryLines = 0;
  var invalidLines = 0;
  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('//') || line.startsWith('#')) {
      continue;
    }
    final match = _deckLinePattern.firstMatch(line);
    if (match == null) {
      invalidLines++;
      continue;
    }
    final count = int.tryParse(match.group(1)!);
    if (count == null || count <= 0) {
      invalidLines++;
      continue;
    }
    entryLines++;
    totalCards += count;
  }
  return (
    totalCards: totalCards,
    entryLines: entryLines,
    invalidLines: invalidLines,
  );
}

/// How a new deck begins.
sealed class const NewDeckChoice();

/// As a copy of [starter].
final class const NewDeckFromStarter(final StarterDeck starter)
    extends NewDeckChoice;

/// With no cards, for a Leader that the player picks next.
final class const NewEmptyDeck() extends NewDeckChoice;

/// With the cards that are in a picture, which the player picks next.
final class const NewDeckFromPicture() extends NewDeckChoice;

/// The bot builds it for a Leader: any, or one that the player picks next.
final class const NewDeckFromBot({required final bool picksLeader})
    extends NewDeckChoice;

/// Asks whether a new deck starts empty or as one of the [newDeckChoices] of
/// [catalog], or, if [hasBot], whether the bot builds it, or, if
/// [readsPictures], whether it is in a picture.
Future<NewDeckChoice?> showNewDeckDialog(
  BuildContext context,
  CardCatalog catalog, {
  bool hasBot = false,
  bool readsPictures = false,
}) => showRealmDialog<NewDeckChoice>(
  context: context,
  builder: (context) =>
      _NewDeckDialog(catalog, hasBot: hasBot, readsPictures: readsPictures),
);

class _NewDeckDialog extends StatelessWidget {
  const _NewDeckDialog(
    this.catalog, {
    required this.hasBot,
    required this.readsPictures,
  });

  final CardCatalog catalog;
  final bool hasBot;
  final bool readsPictures;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final choices = newDeckChoices(catalog);
    final leader = catalog.words.leader;
    return RealmDialog(
      key: const ValueKey('corsair_decks_new_deck_dialog'),
      maxWidth: 480,
      fillsWidth: true,
      title: const Text('New Deck'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 10,
        children: [
          Text(
            'Choose every card yourself:',
            style: texts.small.copyWith(color: colors.inkSoft),
          ),
          Semantics(
            identifier: 'corsair_decks_new_empty',
            child: RealmButton(
              key: const ValueKey('corsair_decks_new_empty'),
              onPressed: () => Navigator.of(context).pop(const NewEmptyDeck()),
              icon: const Icon(RealmIcons.add),
              child: Text('Pick a $leader and start empty'),
            ),
          ),
          if (readsPictures) ...[
            Text(
              'Copy one from a picture of its cards, or from a screenshot of '
              'its list:',
              style: texts.small.copyWith(color: colors.inkSoft),
            ),
            Semantics(
              identifier: 'corsair_decks_new_picture',
              child: RealmButton(
                key: const ValueKey('corsair_decks_new_picture'),
                onPressed: () =>
                    Navigator.of(context).pop(const NewDeckFromPicture()),
                icon: const Icon(RealmIcons.image),
                child: const Text('From a picture'),
              ),
            ),
          ],
          if (hasBot) ...[
            Text(
              'Let the bot build one. It plays thousands of matches to find '
              'good cards:',
              style: texts.small.copyWith(color: colors.inkSoft),
            ),
            for (final (name, label, icon, picksLeader) in [
              ('random', 'For a random $leader', RealmIcons.shuffle, false),
              ('leader', 'For a $leader that I choose', RealmIcons.user, true),
            ])
              Semantics(
                identifier: 'corsair_decks_new_bot_$name',
                child: RealmButton(
                  key: ValueKey('corsair_decks_new_bot_$name'),
                  onPressed: () =>
                      Navigator.of(context)
                          .pop(NewDeckFromBot(picksLeader: picksLeader)),
                  icon: Icon(icon),
                  child: Text(label),
                ),
              ),
          ],
          Text(
            choices.every((d) => CardColor.values.asNameMap()[d.id] != null)
                ? 'Choose a starter color to seed your new deck:'
                : 'Choose a starter deck to seed your new deck:',
            style: texts.small.copyWith(color: colors.inkSoft),
          ),
          Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            spacing: 6,
            children: [
              for (final starter in choices)
                _StarterDeckCard(
                  words: catalog.words,
                  starter: starter,
                  leader: catalog[starter.deck.leaderId],
                  onPressed: () =>
                      Navigator.of(context).pop(NewDeckFromStarter(starter)),
                ),
            ],
          ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_decks_new_deck_cancel',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_new_deck_cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
      ],
    );
  }
}

class _StarterDeckCard extends StatelessWidget {
  const _StarterDeckCard({
    required this.words,
    required this.starter,
    required this.leader,
    required this.onPressed,
  });

  final StarterDeck starter;
  final GameWords words;
  final CardDefinition? leader;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final StarterDeck(:id, :deck) = starter;
    final leader = this.leader;
    final color = leader?.colors.firstOrNull ?? CardColor.red;
    final accent = cardColorAccent(color, brightness);

    return Semantics(
      identifier: 'corsair_decks_new_color_$id',
      child: RealmPressable(
        key: ValueKey('corsair_decks_new_color_$id'),
        part: .small,
        onPressed: onPressed,
        child: DecoratedBox(
          decoration: RealmStyle.of(context)
              .plate(.small, color: colors.surface, line: colors.line),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: .stretch,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(9),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .start,
                      spacing: 2,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            CardColorDot(color: color),
                            Text(cardColorLabel(color), style: texts.name),
                            Expanded(
                              child: Text(
                                '· ${deck.name}',
                                style: texts.small.copyWith(
                                  color: colors.inkSoft,
                                ),
                                maxLines: 1,
                                overflow: .ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if (leader != null)
                          Text(
                            '${leader.nameWithId} · ${words.life} ${leader.life ?? 0} · '
                            'Power ${leader.power ?? 0}',
                            style: texts.tiny.copyWith(color: colors.inkSoft),
                            maxLines: 1,
                            overflow: .ellipsis,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a modal listing every Leader card in [catalog] with live search and
/// color filters so the player can switch their active Leader. With [leaders],
/// only those.
Future<String?> showLeaderPickerDialog(
  BuildContext context, {
  required CardCatalog catalog,
  required String selectedLeaderId,
  List<CardDefinition>? leaders,
}) => showRealmDialog<String>(
  context: context,
  builder: (context) => _LeaderPickerDialog(
    catalog: catalog,
    selectedLeaderId: selectedLeaderId,
    leaders: leaders,
  ),
);

class _LeaderPickerDialog extends StatefulWidget {
  const _LeaderPickerDialog({
    required this.catalog,
    required this.selectedLeaderId,
    required this.leaders,
  });

  final CardCatalog catalog;
  final String selectedLeaderId;
  final List<CardDefinition>? leaders;

  @override
  State<_LeaderPickerDialog> createState() => _LeaderPickerDialogState();
}

class _LeaderPickerDialogState extends State<_LeaderPickerDialog> {
  final _searchController = TextEditingController();
  String _query = '';
  CardColor? _selectedColor;

  late final List<CardDefinition> _allLeaders = [
    for (final card in widget.leaders ?? widget.catalog.manifest.cards)
      if (card.type == .leader) card,
  ]..sort((a, b) => a.id.compareTo(b.id));

  late final List<CardColor> _availableColors = [
    for (final color in CardColor.values)
      if (_allLeaders.any((leader) => leader.colors.contains(color))) color,
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _query = '';
    });
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _selectedColor = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final words = widget.catalog.words;
    final filtered = filterLeaders(
      _allLeaders,
      query: _query,
      color: _selectedColor,
      words: words,
    );
    final hasFilters = _query.trim().isNotEmpty || _selectedColor != null;
    final leaders = words.leaders.toLowerCase();
    final showPackBadge = widget.catalog.packs.length > 1;

    return RealmDialog(
      key: const ValueKey('corsair_decks_leader_dialog'),
      maxWidth: 540,
      fillsWidth: true,
      title: Text('Select ${words.leader}'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 10,
        children: [
          Semantics(
            identifier: 'corsair_decks_leader_search_field',
            label: 'Search $leaders',
            child: RealmTextField(
              key: const ValueKey('corsair_decks_leader_search_field'),
              controller: _searchController,
              hint: 'Search $leaders by name, ID, trait, or effect…',
              prefix: const Icon(RealmIcons.search),
              suffix: _query.isNotEmpty
                  ? RealmIconButton(
                      key: const ValueKey('corsair_decks_leader_search_clear'),
                      tooltip: 'Clear search',
                      onPressed: _clearSearch,
                      icon: const Icon(RealmIcons.close),
                    )
                  : null,
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          if (_availableColors.length > 1)
            Wrap(
              spacing: 6,
              runSpacing: 2,
              children: [
                Semantics(
                  identifier: 'corsair_decks_leader_color_all',
                  child: RealmChip(
                    key: const ValueKey('corsair_decks_leader_color_all'),
                    selected: _selectedColor == null,
                    onSelected: (_) => setState(() => _selectedColor = null),
                    child: const Text('All'),
                  ),
                ),
                for (final color in _availableColors)
                  Semantics(
                    identifier: 'corsair_decks_leader_color_${color.name}',
                    child: RealmChip(
                      key: ValueKey('corsair_decks_leader_color_${color.name}'),
                      icon: CardColorDot(color: color),
                      selected: _selectedColor == color,
                      onSelected: (selected) => setState(
                        () => _selectedColor = selected ? color : null,
                      ),
                      child: Text(cardColorLabel(color)),
                    ),
                  ),
              ],
            ),
          Text(
            'Showing ${filtered.length} of ${_allLeaders.length} $leaders',
            key: const ValueKey('corsair_decks_leader_count'),
            style: texts.small.copyWith(color: colors.inkSoft),
          ),
          if (filtered.isEmpty)
            DecoratedBox(
              key: const ValueKey('corsair_decks_leader_empty'),
              decoration: RealmStyle.of(context)
                  .plate(.small, color: colors.surface, line: colors.line),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: .min,
                  spacing: 10,
                  children: [
                    Text(
                      'No $leaders match the current filters.',
                      style: texts.body.copyWith(color: colors.inkSoft),
                      textAlign: .center,
                    ),
                    if (hasFilters)
                      Semantics(
                        identifier: 'corsair_decks_leader_clear_filters',
                        child: RealmButton.soft(
                          key: const ValueKey(
                            'corsair_decks_leader_clear_filters',
                          ),
                          onPressed: _clearFilters,
                          child: const Text('Clear Filters'),
                        ),
                      ),
                  ],
                ),
              ),
            )
          else
            Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                for (final leader in filtered)
                  _LeaderOptionCard(
                    words: words,
                    leader: leader,
                    selected: leader.id == widget.selectedLeaderId,
                    packId: showPackBadge
                        ? widget.catalog.packIdFor(leader.id)
                        : null,
                    onPressed: () => Navigator.of(context).pop(leader.id),
                  ),
              ],
            ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_decks_leader_cancel',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_leader_cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    );
  }
}

class _LeaderOptionCard extends StatelessWidget {
  const _LeaderOptionCard({
    required this.words,
    required this.leader,
    required this.selected,
    required this.onPressed,
    this.packId,
  });

  final GameWords words;
  final CardDefinition leader;
  final bool selected;
  final String? packId;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final accent = leader.colors.isNotEmpty
        ? cardColorAccent(leader.colors.first, brightness)
        : colors.brand;
    final seenTraits = <String>{};
    final traits = [
      for (final rawTrait in leader.traits)
        if (rawTrait.trim() case final trait
            when trait.isNotEmpty && seenTraits.add(trait))
          trait,
    ].take(_maxVisibleTraits);
    final effectPreview = leader.effectText.trim();

    return Semantics(
      identifier: 'corsair_decks_leader_option_${leader.id}',
      child: RealmPressable(
        key: ValueKey('corsair_decks_leader_option_${leader.id}'),
        selected: selected,
        part: .small,
        onPressed: onPressed,
        child: DecoratedBox(
          decoration: RealmStyle.of(context).plate(
            .small,
            color: selected ? colors.raised : colors.surface,
            line: selected ? colors.brand : colors.line,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: .stretch,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(9),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .start,
                      spacing: 6,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            for (final color in leader.colors)
                              CardColorDot(color: color, size: 12),
                            Expanded(
                              child: Text(
                                leader.name,
                                style: texts.name,
                                maxLines: 1,
                                overflow: .ellipsis,
                              ),
                            ),
                            if (selected)
                              const RealmTag(
                                tone: .good,
                                icon: Icon(RealmIcons.check),
                                child: Text('Selected'),
                              ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            RealmTag(child: Text(leader.id)),
                            RealmTag(
                              child: Text('${words.life} ${leader.life ?? 0}'),
                            ),
                            RealmTag(child: Text('Power ${leader.power ?? 0}')),
                            if (packId case final pack?)
                              RealmTag(tone: .brand, child: Text(pack)),
                            for (final keyword in keywordsBesideText(
                              leader,
                              words,
                            ))
                              KeywordSign(keyword, style: texts.small),
                            for (final trait in traits)
                              RealmTag(child: Text(trait)),
                          ],
                        ),
                        if (effectPreview.isNotEmpty)
                          EffectText(
                            effectPreview,
                            words: words,
                            style: texts.small.copyWith(color: colors.inkSoft),
                            maxLines: 2,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the Import / Export Text decklist dialog using `<count>x<cardId>`
/// lines (e.g. `1xEX01-001\n4xEX01-002`) or versioned `CSR1.` share codes.
///
/// [onImport] returns `null` if the player decides not to import after all.
Future<void> showImportExportDialog(
  BuildContext context, {
  required String initialText,
  required FutureOr<DeckParseResult?> Function(String text) onImport,
  String? initialShareCode,
}) => showRealmDialog<void>(
  context: context,
  builder: (context) => _ImportExportDialog(
    initialText: initialText,
    initialShareCode: initialShareCode,
    onImport: onImport,
  ),
);

class _ImportExportDialog extends StatefulWidget {
  const _ImportExportDialog({
    required this.initialText,
    required this.onImport,
    this.initialShareCode,
  });

  final String initialText;
  final String? initialShareCode;
  final FutureOr<DeckParseResult?> Function(String text) onImport;

  @override
  State<_ImportExportDialog> createState() => _ImportExportDialogState();
}

class _ImportExportDialogState extends State<_ImportExportDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  late final TextEditingController _shareCodeController = TextEditingController(
    text: widget.initialShareCode ?? '',
  );
  late DeckImportInputSummary _summary = summarizeDeckImportInput(
    widget.initialText,
  );
  List<DeckValidationIssue> _issues = const [];
  String? _copiedNotice;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onDecklistChanged);
    _shareCodeController.addListener(_onShareCodeChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onDecklistChanged);
    _shareCodeController.removeListener(_onShareCodeChanged);
    _controller.dispose();
    _shareCodeController.dispose();
    super.dispose();
  }

  void _onDecklistChanged() {
    setState(() {
      _summary = summarizeDeckImportInput(_controller.text);
      _copiedNotice = null;
    });
  }

  void _onShareCodeChanged() {
    setState(() {
      _copiedNotice = null;
    });
  }

  void _clearDecklistText() {
    _controller.clear();
    setState(() {
      _summary = const DeckImportInputSummary(kind: .empty);
      _issues = const [];
      _copiedNotice = null;
    });
  }

  Future<void> _copyToClipboard(String value, String notice) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    setState(() {
      _copiedNotice = notice;
    });
  }

  Future<void> _handleImport(String rawInput) async {
    final result = await widget.onImport(rawInput);
    if (result == null || !mounted) {
      return;
    }
    if (result.deck != null && result.issues.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _issues = result.issues;
      _copiedNotice = result.deck != null
          ? 'Imported draft with ${result.issues.length} legality issue(s).'
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final canCopyCode = _shareCodeController.text.trim().isNotEmpty;
    final canCopyText = _controller.text.trim().isNotEmpty;
    final visibleIssues = _issues.take(_maxVisibleIssues);
    final hiddenIssueCount = _issues.length - _maxVisibleIssues;

    return RealmDialog(
      key: const ValueKey('corsair_decks_import_export_dialog'),
      maxWidth: 540,
      fillsWidth: true,
      title: const Text('Import / Export Decklist'),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          if (widget.initialShareCode != null) ...[
            Semantics(
              identifier: 'corsair_decks_share_code_field',
              child: RealmTextField(
                key: const ValueKey('corsair_decks_share_code_field'),
                controller: _shareCodeController,
                maxLines: 2,
                label: 'Share Code (CSR1)',
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Semantics(
                  identifier: 'corsair_decks_copy_code_button',
                  child: RealmButton.outline(
                    key: const ValueKey('corsair_decks_copy_code_button'),
                    onPressed: canCopyCode
                        ? () => _copyToClipboard(
                            _shareCodeController.text,
                            'Copied share code to clipboard.',
                          )
                        : null,
                    child: const Text('Copy Code'),
                  ),
                ),
                Semantics(
                  identifier: 'corsair_decks_import_code_button',
                  child: RealmButton.soft(
                    key: const ValueKey('corsair_decks_import_code_button'),
                    onPressed: () =>
                        unawaited(_handleImport(_shareCodeController.text)),
                    child: const Text('Import Code'),
                  ),
                ),
              ],
            ),
          ],
          Text(
            'Format: one card per line as <count>x<cardId> '
            '(e.g. 1xEX01-001 and 4xEX01-002), or a CSR1. share code.',
            style: texts.small.copyWith(color: colors.inkSoft),
          ),
          Semantics(
            identifier: 'corsair_decks_import_export_field',
            child: RealmTextField(
              key: const ValueKey('corsair_decks_import_export_field'),
              controller: _controller,
              maxLines: 12,
              minLines: 6,
              label: 'Decklist Text',
            ),
          ),
          _ImportSummaryRow(
            summary: _summary,
            showClear: _controller.text.isNotEmpty,
            onClear: _clearDecklistText,
          ),
          if (_copiedNotice case final notice?)
            Text(
              notice,
              key: const ValueKey('corsair_decks_import_export_notice'),
              style: texts.small.copyWith(color: colors.brand),
            ),
          if (_issues.isNotEmpty)
            DecoratedBox(
              key: const ValueKey('corsair_decks_import_issues'),
              decoration: RealmStyle.of(context)
                  .plate(.control, color: colors.dangerSoft),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: .start,
                  spacing: 4,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Icon(
                          RealmIcons.warningCircle,
                          size: 16,
                          color: colors.onDangerSoft,
                        ),
                        Text(
                          counted(_issues.length, 'issue'),
                          style: texts.label.copyWith(
                            color: colors.onDangerSoft,
                          ),
                        ),
                      ],
                    ),
                    for (final issue in visibleIssues)
                      Text(
                        '• ${issue.message}',
                        style: texts.small.copyWith(color: colors.onDangerSoft),
                      ),
                    if (hiddenIssueCount > 0)
                      Text(
                        '+$hiddenIssueCount more '
                        '${hiddenIssueCount == 1 ? 'issue' : 'issues'}',
                        style: texts.small.copyWith(color: colors.onDangerSoft),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_decks_copy_text_button',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_copy_text_button'),
            onPressed: canCopyText
                ? () => _copyToClipboard(
                    _controller.text,
                    'Copied decklist to clipboard.',
                  )
                : null,
            child: const Text('Copy Text'),
          ),
        ),
        Semantics(
          identifier: 'corsair_decks_import_export_close',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_import_export_close'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ),
        Semantics(
          identifier: 'corsair_decks_apply_import_button',
          child: RealmButton(
            key: const ValueKey('corsair_decks_apply_import_button'),
            onPressed: () => unawaited(_handleImport(_controller.text)),
            child: const Text('Import'),
          ),
        ),
      ],
    );
  }
}

class _ImportSummaryRow extends StatelessWidget {
  const _ImportSummaryRow({
    required this.summary,
    required this.showClear,
    required this.onClear,
  });

  final DeckImportInputSummary summary;
  final bool showClear;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final tags = switch (summary.kind) {
      .empty => const <Widget>[RealmTag(child: Text('Empty'))],
      .shareCode => <Widget>[
        const RealmTag(tone: .brand, child: Text('Share Code (CSR1)')),
        if (summary.totalCards > 0)
          RealmTag(child: Text(counted(summary.totalCards, 'card'))),
      ],
      .invalidShareCode => const <Widget>[
        RealmTag(tone: .bad, child: Text('Invalid share code')),
      ],
      .decklistText => <Widget>[
        if (summary.totalCards > 0)
          RealmTag(
            tone: .brand,
            child: Text(counted(summary.totalCards, 'card')),
          )
        else
          const RealmTag(child: Text('0 cards')),
        RealmTag(child: Text(counted(summary.entryLines, 'line'))),
        if (summary.invalidLines > 0)
          RealmTag(
            tone: .attention,
            child: Text('${summary.invalidLines} unrecognized'),
          ),
      ],
    };

    return Column(
      key: const ValueKey('corsair_decks_import_summary'),
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      spacing: 4,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: .center,
                children: tags,
              ),
            ),
            if (showClear)
              Semantics(
                identifier: 'corsair_decks_clear_text_button',
                child: RealmButton.quiet(
                  key: const ValueKey('corsair_decks_clear_text_button'),
                  onPressed: onClear,
                  child: const Text('Clear'),
                ),
              ),
          ],
        ),
        if (summary.errorMessage case final error?)
          Text(error, style: texts.small.copyWith(color: colors.danger)),
      ],
    );
  }
}
