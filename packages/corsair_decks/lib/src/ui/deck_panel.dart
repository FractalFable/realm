import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_builder_cubit.dart';
import '../cubit/deck_builder_state.dart';
import 'cost_curve_chart.dart';
import 'deck_card_details.dart';
import 'deck_card_face.dart';
import 'deck_card_tile.dart';
import 'deck_color_visuals.dart';
import 'deck_stats_panel.dart';

bool _isRightSize(int total, GameRules rules) =>
    total >= rules.minDeckSize && total <= rules.maxDeckSize;

/// What keeps the deck from being legal, without a wrong number of cards. The
/// number says that itself, and a message for it would move the deck while
/// people add cards.
List<DeckValidationIssue> deckIssuesBesideSize(
  DeckBuilderReady state,
  CardCatalog catalog,
) => [
  for (final issue in state.validationIssues)
    if (_isRightSize(state.totalMainDeckCards, catalog.rules) ||
        issue.code != .wrongMainDeckSize)
      issue,
];

/// The open deck: its Leader, its cost curve, and all of its cards. Everything
/// else about it is behind a button.
class DeckPanel extends StatelessWidget {
  /// Creates the panel for [state].
  const DeckPanel({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.onPickLeader,
    super.key,
  });

  /// The width of the panel.
  final double width;

  /// Knows the cards.
  final CardCatalog catalog;

  /// The open deck.
  final DeckBuilderReady state;

  /// Draws the pictures of the cards.
  final DeckArtBuilder? art;

  /// Asks for another Leader.
  final VoidCallback onPickLeader;

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final format = state.selectedFormat(catalog);
    int costOf(DeckEntry entry) => catalog[entry.cardId]?.cost ?? 99;
    final entries = List<DeckEntry>.of(state.entries)
      ..sort((a, b) {
        final byCost = costOf(a).compareTo(costOf(b));
        return byCost != 0 ? byCost : a.cardId.compareTo(b.cardId);
      });
    final room = width - 32;
    final columns = math.max(2, (room + _gap) ~/ (104 + _gap));
    // A little less, or rounding puts the last one on the next line.
    final tileWidth = (room - _gap * (columns - 1)) / columns - 0.01;

    final total = state.totalMainDeckCards;
    final issues = deckIssuesBesideSize(state, catalog);

    return DeckHighlighter(
      cards: [for (final entry in entries) catalog[entry.cardId]],
      deck: state.activeDeckId,
      child: ListView(
        key: const ValueKey('corsair_decks_deck_panel'),
        padding: const .fromLTRB(16, 12, 16, 24),
        children: [
          _LeaderBanner(
            width: room,
            catalog: catalog,
            state: state,
            art: art,
            onPickLeader: onPickLeader,
          ),
          if (issues.isNotEmpty) ...[
            const SizedBox(height: 12),
            _Issues(issues: issues),
          ],
          const SizedBox(height: 12),
          DeckCostCurveChart(
            words: catalog.words,
            key: const ValueKey('corsair_decks_cost_curve'),
            costCounts: state.costCurve(catalog),
            totalCards: state.totalMainDeckCards,
            showsDetails: false,
            size: _DeckSize(
              total: total,
              needed: catalog.rules.deckSizeLabel,
              isRight: _isRightSize(total, catalog.rules),
            ),
            counterCounts: computeDeckStats(
              state.entries,
              catalog,
            ).counterCounts,
            action: Semantics(
              identifier: 'corsair_decks_stats_button',
              child: RealmButton.quiet(
                key: const ValueKey('corsair_decks_stats_button'),
                onPressed: () => _showStats(context),
                icon: const Icon(RealmIcons.chartBar),
                child: const Text('Statistics'),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (entries.isEmpty)
            Text(
              'Add cards from the Card Pool to build your deck.',
              style: texts.body.copyWith(color: colors.inkSoft),
            )
          else
            Wrap(
              spacing: _gap,
              runSpacing: 4,
              children: [
                for (final entry in entries)
                  if (catalog[entry.cardId] case final card?)
                    SizedBox(
                      key: ValueKey('corsair_decks_deck_row_${entry.cardId}'),
                      width: tileWidth,
                      child: HighlightedCard(
                        card: card,
                        child: DeckCardTile(
                          card: card,
                          art: art,
                          isSmall: true,
                          marksChosen: false,
                          words: catalog.words,
                          keyPrefix: 'corsair_decks_deck',
                          count: entry.count,
                          maxCopies: catalog.maxCopiesFor(
                            card.baseCardId,
                            format: format,
                          ),
                          onAdd: () => cubit.addCard(entry.cardId),
                          onAddPlayset: () =>
                              cubit.addCard(entry.cardId, copies: 4),
                          onRemove: () => cubit.removeCard(entry.cardId),
                        ),
                      ),
                    )
                  else
                    HighlightedCard(
                      key: ValueKey('corsair_decks_deck_row_${entry.cardId}'),
                      card: null,
                      child: _UnknownCard(
                        entry: entry,
                        onRemove: () => cubit.removeCard(entry.cardId),
                      ),
                    ),
              ],
            ),
        ],
      ),
    );
  }

  void _showStats(BuildContext context) => showRealmDialog<void>(
    context: context,
    builder: (context) => RealmDialog(
      key: const ValueKey('corsair_decks_stats_dialog'),
      title: const Text('Statistics'),
      content: Column(
        crossAxisAlignment: .stretch,
        mainAxisSize: .min,
        spacing: 12,
        children: [
          DeckCostCurveChart(
            words: catalog.words,
            costCounts: state.costCurve(catalog),
            totalCards: state.totalMainDeckCards,
          ),
          DeckStatsPanel(
            words: catalog.words,
            key: const ValueKey('corsair_decks_stats_panel'),
            stats: computeDeckStats(state.entries, catalog),
          ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_decks_stats_close',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_decks_stats_close'),
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    ),
  ).ignore();
}

/// The Leader with its card, and what the deck is built for.
class _LeaderBanner extends StatelessWidget {
  const _LeaderBanner({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.onPickLeader,
  });

  final double width;
  final CardCatalog catalog;
  final DeckBuilderReady state;
  final DeckArtBuilder? art;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final words = catalog.words;
    final leader = catalog[state.leaderId];
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final isNarrow = width < 300 * scale;
    final tint = switch (leader?.colors.firstOrNull) {
      final color? => cardColorAccent(color, brightness),
      null => colors.brand,
    };
    final text = Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      spacing: 4,
      children: [
        Text(words.leader, style: texts.small),
        Semantics(
          header: true,
          child: Text(
            leader?.nameWithId ?? 'Unknown ${words.leader} (${state.leaderId})',
            style: texts.heading,
          ),
        ),
        if (leader != null)
          Text.rich(
            TextSpan(
              children: [
                for (final color in leader.colors)
                  WidgetSpan(
                    alignment: .middle,
                    child: Padding(
                      padding: const .only(right: 6),
                      child: CardColorDot(color: color),
                    ),
                  ),
                TextSpan(
                  text:
                      '${leader.colors.map(cardColorLabel).join(' / ')} • '
                      '${words.life} ${leader.life ?? 0} • '
                      'Power ${leader.power ?? 0}',
                ),
              ],
            ),
            style: texts.small,
          ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Semantics(
              identifier: 'corsair_decks_leader_picker',
              child: RealmButton.outline(
                key: const ValueKey('corsair_decks_leader_picker'),
                onPressed: onPickLeader,
                child: Text('Change ${words.leader}'),
              ),
            ),
            Semantics(
              identifier: 'corsair_decks_format_picker',
              child: RealmMenuButton<String?>.text(
                key: const ValueKey('corsair_decks_format_picker'),
                icon: const Icon(RealmIcons.chevronDown),
                selected: state.selectedFormatId,
                onSelected: context.read<DeckBuilderCubit>().setFormat,
                options: [
                  const RealmOption(
                    value: null,
                    key: ValueKey('corsair_decks_format_all'),
                    identifier: 'corsair_decks_format_all',
                    child: Text('All Packs'),
                  ),
                  for (final format in catalog.formats)
                    RealmOption(
                      value: format.id,
                      key: ValueKey('corsair_decks_format_${format.id}'),
                      identifier: 'corsair_decks_format_${format.id}',
                      child: Text(format.name),
                    ),
                ],
                child: Text(
                  'Format: ${state.selectedFormat(catalog)?.name ?? 'All Packs'}',
                ),
              ),
            ),
          ],
        ),
      ],
    );
    final card = leader == null
        ? null
        : SizedBox(
            width: 112,
            child: HighlightedCard(
              card: leader,
              isLeader: true,
              child: Semantics(
                identifier: 'corsair_decks_leader_details',
                label: deckCardSummary(leader, words),
                hint: 'Shows all of the card',
                button: true,
                excludeSemantics: true,
                onTap: () => _showLeader(context, leader),
                child: RealmPressable(
                  key: const ValueKey('corsair_decks_leader_details'),
                  corners: deckCardCorners,
                  onPressed: () => _showLeader(context, leader),
                  child: DeckCardFace(
                    card: leader,
                    art: art,
                    words: words,
                    isSmall: true,
                    keyPrefix: 'corsair_decks_leader',
                  ),
                ),
              ),
            ),
          );
    return RealmCard(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color.lerp(colors.surface, tint, 0.16)!,
              Color.lerp(colors.surface, tint, 0.03)!,
            ],
          ),
        ),
        child: Padding(
          padding: const .all(12),
          child: isNarrow
              ? Column(
                  crossAxisAlignment: .start,
                  spacing: 12,
                  children: [?card, text],
                )
              : Row(
                  spacing: 16,
                  children: [
                    ?card,
                    Expanded(child: text),
                  ],
                ),
        ),
      ),
    );
  }

  void _showLeader(BuildContext context, CardDefinition leader) =>
      showDeckCardDetails(
        context,
        card: leader,
        words: catalog.words,
        traits: normalizedCardTraits(leader),
        art: art,
      ).ignore();
}

/// How many cards the deck has of those it needs, red while that is wrong.
class const _DeckSize({
  required final int total,
  required final String needed,
  required final bool isRight,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      label:
          '$total ${total == 1 ? 'card' : 'cards'} in the deck, '
          '${isRight ? 'as it should be' : 'must be $needed'}',
      excludeSemantics: true,
      child: Text(
        '$total/$needed',
        key: const ValueKey('corsair_decks_deck_size'),
        style: texts.name.copyWith(color: isRight ? null : colors.danger),
      ),
    );
  }
}

/// What else keeps the deck from being legal.
class _Issues extends StatelessWidget {
  const _Issues({required this.issues});

  final List<DeckValidationIssue> issues;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        key: const ValueKey('corsair_decks_legality_banner'),
        decoration: RealmStyle.of(context)
            .plate(.control, color: colors.dangerSoft),
        child: Padding(
          padding: const .all(12),
          child: Row(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Icon(
                RealmIcons.warningCircle,
                size: 20,
                color: colors.onDangerSoft,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  spacing: 4,
                  children: [
                    for (final issue in issues)
                      Text(
                        issue.message,
                        style: texts.small.copyWith(color: colors.onDangerSoft),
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
}

/// A card in the deck that the catalog does not know. It can only go away.
class _UnknownCard extends StatelessWidget {
  const _UnknownCard({required this.entry, required this.onRemove});

  final DeckEntry entry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          '${entry.count}× ${entry.cardId}, unknown card',
          style: context.texts.body,
        ),
      ),
      RealmIconButton(
        key: ValueKey('corsair_decks_deck_remove_${entry.cardId}'),
        tooltip: 'Remove one ${entry.cardId}',
        onPressed: onRemove,
        icon: const Icon(RealmIcons.minusCircle),
      ),
    ],
  );
}
