import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_builder_cubit.dart';
import '../cubit/deck_builder_state.dart';
import 'cost_curve_chart.dart';
import 'deck_card_face.dart';
import 'deck_card_tile.dart';
import 'deck_color_visuals.dart';
import 'deck_dialogs.dart';
import 'deck_header.dart';
import 'deck_pool_filters.dart';
import 'deck_stats_panel.dart';
import 'leave_deck_dialog.dart';
import 'opening_hand_dialog.dart';

/// The width from which the pool and the deck are side by side.
const double deckBuilderExpandedBreakpoint = 840;

/// Responsive deck builder for Corsair.
///
/// Requires a [DeckBuilderCubit] above it in the widget tree. Renders a
/// compact tabbed layout below [deckBuilderExpandedBreakpoint] and a 2-pane
/// card browser + deck panel layout at or above it.
class DeckBuilderScreen extends StatefulWidget {
  /// Creates the deck builder screen backed by [catalog].
  const DeckBuilderScreen({
    required this.catalog,
    super.key,
    this.art,
    this.onPlaySolo,
    this.onSelectForOnline,
    this.onShowMissing,
    this.onGetHelp,
    this.onBuild,
  });

  /// Active card catalog used to browse cards and resolve metadata.
  final CardCatalog catalog;

  /// Draws the pictures of the cards. Without it they are drawn as text.
  final DeckArtBuilder? art;

  /// Invoked when the player taps "Play Solo" with a legal deck.
  final void Function(DeckList deck)? onPlaySolo;

  /// Optional callback invoked when the player selects a saved legal deck for
  /// online play.
  final void Function(SavedDeckDto deck)? onSelectForOnline;

  /// Optional callback that shows which cards of the open deck the player does
  /// not own.
  final void Function(DeckList deck)? onShowMissing;

  /// Optional callback that looks for better cards for the open deck, which may
  /// lack cards, in its format.
  final void Function(DeckList deck, GameFormat? format)? onGetHelp;

  /// Optional callback that builds a deck in a format for a Leader, by its card
  /// ID, or for a random one.
  final void Function(String? leaderId, GameFormat? format)? onBuild;

  @override
  State<DeckBuilderScreen> createState() => _DeckBuilderScreenState();
}

class _DeckBuilderScreenState extends State<DeckBuilderScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initial = context.read<DeckBuilderCubit>().state;
    if (initial is DeckBuilderReady) {
      _syncControllers(initial);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _syncControllers(DeckBuilderReady state) {
    if (_nameController.text != state.draftName) {
      _nameController.value = TextEditingValue(
        text: state.draftName,
        selection: TextSelection.collapsed(offset: state.draftName.length),
      );
    }
    if (_searchController.text != state.searchQuery) {
      _searchController.value = TextEditingValue(
        text: state.searchQuery,
        selection: TextSelection.collapsed(offset: state.searchQuery.length),
      );
    }
  }

  Future<void> _handleNewDeck(BuildContext context) async {
    final cubit = context.read<DeckBuilderCubit>();
    final format = switch (cubit.state) {
      final DeckBuilderReady ready => ready.selectedFormat(cubit.catalog),
      _ => null,
    };
    final leaders = widget.onBuild == null
        ? const <CardDefinition>[]
        : DeckForge(cubit.catalog).leadersFor(format);
    final choice = await showNewDeckDialog(
      context,
      cubit.catalog,
      hasBot: leaders.isNotEmpty,
    );
    if (!context.mounted) {
      return;
    }
    switch (choice) {
      case null:
        return;
      case NewDeckFromStarter(:final starter):
        if (await confirmLeavingDeck(context) && context.mounted) {
          context.read<DeckBuilderCubit>().createNewDeck(starter);
        }
      case NewDeckFromBot(:final picksLeader):
        // The open deck stays as it is.
        final leaderId = picksLeader
            ? await showLeaderPickerDialog(
                context,
                catalog: cubit.catalog,
                selectedLeaderId: '',
                leaders: leaders,
              )
            : null;
        if (context.mounted && (leaderId != null || !picksLeader)) {
          widget.onBuild?.call(leaderId, format);
        }
    }
  }

  Future<void> _handlePickLeader(
    BuildContext context,
    String currentLeaderId,
  ) async {
    final chosen = await showLeaderPickerDialog(
      context,
      catalog: widget.catalog,
      selectedLeaderId: currentLeaderId,
    );
    if (!context.mounted || chosen == null) {
      return;
    }
    context.read<DeckBuilderCubit>().setLeader(chosen);
  }

  Future<void> _handleImportExport(BuildContext context) async {
    final cubit = context.read<DeckBuilderCubit>();
    // After the first import, only what came from this dialog can get lost.
    var hasImported = false;
    await showImportExportDialog(
      context,
      initialText: cubit.exportToText(),
      initialShareCode: cubit.exportShareCode(),
      onImport: (text) async {
        if (!hasImported &&
            cubit.importLosesWork(text) &&
            !(context.mounted && await confirmLeavingDeck(context))) {
          return null;
        }
        final before = cubit.openDeck;
        final result = cubit.importFromText(text);
        hasImported =
            hasImported ||
            before != null &&
                !(cubit.openDeck?.hasSameCards(
                      before.leaderId,
                      before.entries,
                    ) ??
                    true);
        return result;
      },
    );
  }

  Future<void> _handleTestHand(BuildContext context, DeckBuilderReady state) =>
      showOpeningHandDialog(
        context,
        catalog: widget.catalog,
        entries: state.entries,
        deckName: state.draftName,
      );

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<DeckBuilderCubit, DeckBuilderState>(
        listenWhen: (previous, current) => current is DeckBuilderReady,
        listener: (context, state) {
          if (state is DeckBuilderReady) {
            _syncControllers(state);
          }
        },
        builder: (context, state) => switch (state) {
          DeckBuilderLoading() => const Center(
            child: RealmSpinner(semanticsLabel: 'Loading decks'),
          ),
          DeckBuilderFailure(:final message) => _FailureView(
            message: message,
            onRetry: context.read<DeckBuilderCubit>().load,
          ),
          final DeckBuilderReady ready => _buildReady(context, ready),
        },
      );

  Widget _buildReady(BuildContext context, DeckBuilderReady state) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final isExpanded =
              constraints.maxWidth >= deckBuilderExpandedBreakpoint;
          final page = Column(
            crossAxisAlignment: .stretch,
            children: [
              DeckHeader(
                catalog: widget.catalog,
                state: state,
                width: constraints.maxWidth,
                showsOnline: isExpanded,
                onNewDeck: () => _handleNewDeck(context),
                onTestHand: () => _handleTestHand(context, state),
                onImportExport: () => _handleImportExport(context),
                onPlaySolo: widget.onPlaySolo,
                onSelectForOnline: widget.onSelectForOnline,
                onShowMissing: widget.onShowMissing,
                onGetHelp: widget.onGetHelp,
              ),
              if (state.statusMessage case final message?)
                _StatusBanner(message: message),
              const RealmDivider(space: 1),
              Expanded(
                child: isExpanded
                    ? _ExpandedBody(
                        key: const ValueKey('corsair_decks_expanded_layout'),
                        width: constraints.maxWidth,
                        catalog: widget.catalog,
                        state: state,
                        art: widget.art,
                        nameController: _nameController,
                        searchController: _searchController,
                        onPickLeader: () =>
                            _handlePickLeader(context, state.leaderId),
                      )
                    : _CompactBody(
                        key: const ValueKey('corsair_decks_compact_layout'),
                        width: constraints.maxWidth,
                        catalog: widget.catalog,
                        state: state,
                        art: widget.art,
                        nameController: _nameController,
                        searchController: _searchController,
                        onPickLeader: () =>
                            _handlePickLeader(context, state.leaderId),
                      ),
              ),
            ],
          );
          // On a sideways phone, large text or the keyboard may leave too
          // little for the list. Then all of this scrolls. The search above the
          // list has to fit into it, or nobody can scroll to its upper part.
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final wide = 400 * scale - 100;
          final least = isExpanded ? wide : math.max(wide, 620 * scale - 320);
          return SingleChildScrollView(
            primary: false,
            child: SizedBox(
              height: math.max(constraints.maxHeight, least),
              child: page,
            ),
          );
        },
      );
}

class _FailureView extends StatelessWidget {
  const _FailureView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(
              'Could not load decks.',
              style: texts.name,
              textAlign: .center,
            ),
            Text(message, style: texts.body, textAlign: .center),
            Semantics(
              identifier: 'corsair_decks_retry_button',
              child: RealmButton(
                key: const ValueKey('corsair_decks_retry_button'),
                onPressed: onRetry,
                child: const Text('Retry'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Semantics(
      liveRegion: true,
      child: ColoredBox(
        color: colors.leafSoft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            message,
            key: const ValueKey('corsair_decks_status_message'),
            style: texts.body.copyWith(color: colors.onLeafSoft),
          ),
        ),
      ),
    );
  }
}

class _CompactBody extends StatelessWidget {
  const _CompactBody({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.nameController,
    required this.searchController,
    required this.onPickLeader,
    super.key,
  });

  final double width;
  final CardCatalog catalog;
  final DeckBuilderReady state;
  final DeckArtBuilder? art;
  final TextEditingController nameController;
  final TextEditingController searchController;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) => RealmTabs(
    tabs: [
      RealmTab(
        key: const ValueKey('corsair_decks_tab_cards'),
        identifier: 'corsair_decks_tab_cards',
        label: 'Card Pool',
        child: _CardPoolPane(
          width: width,
          catalog: catalog,
          state: state,
          art: art,
          searchController: searchController,
        ),
      ),
      RealmTab(
        key: const ValueKey('corsair_decks_tab_deck'),
        identifier: 'corsair_decks_tab_deck',
        label:
            'Deck (${state.totalMainDeckCards}/${catalog.rules.deckSizeLabel})',
        child: _DeckPanelPane(
          catalog: catalog,
          state: state,
          nameController: nameController,
          onPickLeader: onPickLeader,
        ),
      ),
    ],
  );
}

class _ExpandedBody extends StatelessWidget {
  const _ExpandedBody({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.nameController,
    required this.searchController,
    required this.onPickLeader,
    super.key,
  });

  final double width;
  final CardCatalog catalog;
  final DeckBuilderReady state;
  final DeckArtBuilder? art;
  final TextEditingController nameController;
  final TextEditingController searchController;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: .stretch,
    children: [
      Expanded(
        flex: 3,
        child: _CardPoolPane(
          width: (width - 1) * 3 / 5,
          catalog: catalog,
          state: state,
          art: art,
          searchController: searchController,
        ),
      ),
      const RealmDivider.vertical(space: 1),
      Expanded(
        flex: 2,
        child: _DeckPanelPane(
          catalog: catalog,
          state: state,
          nameController: nameController,
          onPickLeader: onPickLeader,
        ),
      ),
    ],
  );
}

class _CardPoolPane extends StatelessWidget {
  const _CardPoolPane({
    required this.width,
    required this.catalog,
    required this.state,
    required this.art,
    required this.searchController,
  });

  final double width;
  final CardCatalog catalog;
  final DeckBuilderReady state;
  final DeckArtBuilder? art;
  final TextEditingController searchController;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final pool = state.filteredPool(catalog);
    final leader = catalog[state.leaderId];
    final colorSummary = leader == null
        ? 'All colors'
        : leader.colors.map(cardColorLabel).join(' / ');

    final searchField = RealmTextField(
      key: const ValueKey('corsair_decks_search_field'),
      controller: searchController,
      onChanged: cubit.setSearchQuery,
      label: 'Search cards',
      hint: 'Name, ID, trait, or effect',
      prefix: const Icon(RealmIcons.search),
      suffix: state.searchQuery.isEmpty
          ? null
          : RealmIconButton(
              key: const ValueKey('corsair_decks_clear_search'),
              tooltip: 'Clear search',
              onPressed: () {
                searchController.clear();
                cubit.setSearchQuery('');
              },
              icon: const Icon(RealmIcons.close),
            ),
    );
    final filters = DeckPoolFilterButton(state: state, catalog: catalog);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final room = width - 32;
    // A phone shows more cards at once, a large screen shows readable ones.
    final isSmall = room < 480;
    final least = isSmall ? 104.0 : math.max(176, 100 + 36 * scale);
    final columns = math.max(1, (room + _gap) ~/ (least + _gap));
    final tileWidth = (room - _gap * (columns - 1)) / columns;

    return CustomScrollView(
      key: const ValueKey('corsair_decks_pool_list'),
      primary: false,
      slivers: [
        // Comes back as soon as people scroll up a little.
        SliverFloatingHeader(
          child: ColoredBox(
            color: colors.ground,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 4,
                children: [
                  if (width - 32 < 280 * scale) ...[
                    searchField,
                    filters,
                  ] else
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(child: searchField),
                        filters,
                      ],
                    ),
                  DeckPoolActiveFilters(state: state, catalog: catalog),
                  Text(
                    '${pool.length} ${pool.length == 1 ? 'card' : 'cards'} • '
                    '$colorSummary',
                    style: texts.tiny,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (pool.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'No cards match the active filters.',
                style: texts.body.copyWith(color: colors.inkSoft),
                textAlign: .center,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: _gap,
                mainAxisSpacing: 8,
                mainAxisExtent:
                    tileWidth / deckCardShape + DeckCardTile.controlsHeight,
              ),
              itemCount: pool.length,
              itemBuilder: (context, index) {
                final card = pool[index];
                return DeckCardTile(
                  words: catalog.words,
                  key: ValueKey('corsair_decks_pool_tile_${card.id}'),
                  card: card,
                  art: art,
                  isSmall: isSmall,
                  count: state.countOf(card.id),
                  maxCopies: catalog.maxCopiesFor(
                    card.baseCardId,
                    format: state.selectedFormat(catalog),
                  ),
                  onAdd: () => cubit.addCard(card.id),
                  onRemove: () => cubit.removeCard(card.id),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _DeckPanelPane extends StatelessWidget {
  const _DeckPanelPane({
    required this.catalog,
    required this.state,
    required this.nameController,
    required this.onPickLeader,
  });

  final CardCatalog catalog;
  final DeckBuilderReady state;
  final TextEditingController nameController;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final leader = catalog[state.leaderId];
    final activeFormat = state.selectedFormat(catalog);
    final sortedEntries = List<DeckEntry>.of(state.entries)
      ..sort((a, b) {
        final costA = catalog[a.cardId]?.cost ?? 99;
        final costB = catalog[b.cardId]?.cost ?? 99;
        final costCompare = costA.compareTo(costB);
        return costCompare != 0 ? costCompare : a.cardId.compareTo(b.cardId);
      });

    return ListView(
      key: const ValueKey('corsair_decks_deck_panel'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Semantics(header: true, child: Text('Active Deck', style: texts.name)),
        const SizedBox(height: 8),
        RealmTextField(
          key: const ValueKey('corsair_decks_name_field'),
          controller: nameController,
          onChanged: cubit.setDeckName,
          label: 'Deck Name',
        ),
        const SizedBox(height: 12),
        _LeaderCard(
          words: catalog.words,
          leader: leader,
          leaderId: state.leaderId,
          onPickLeader: onPickLeader,
        ),
        const SizedBox(height: 12),
        Semantics(
          identifier: 'corsair_decks_format_picker',
          child: RealmSelect<String?>(
            key: const ValueKey('corsair_decks_format_picker'),
            label: 'Format',
            value: state.selectedFormatId,
            onChanged: cubit.setFormat,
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
          ),
        ),
        const SizedBox(height: 12),
        _LegalityBanner(
          state: state,
          deckSize: catalog.rules.deckSizeLabel,
          formatName: activeFormat?.name,
        ),
        const SizedBox(height: 12),
        DeckCostCurveChart(
          words: catalog.words,
          key: const ValueKey('corsair_decks_cost_curve'),
          costCounts: state.costCurve(catalog),
          totalCards: state.totalMainDeckCards,
        ),
        const SizedBox(height: 12),
        DeckStatsPanel(
          words: catalog.words,
          key: const ValueKey('corsair_decks_stats_panel'),
          stats: computeDeckStats(state.entries, catalog),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            'Main Deck (${state.totalMainDeckCards}/${catalog.rules.deckSizeLabel})',
            style: texts.name,
          ),
        ),
        const SizedBox(height: 8),
        if (sortedEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'Add cards from the Card Pool to build your deck.',
              style: texts.body.copyWith(color: colors.inkSoft),
            ),
          )
        else
          for (final entry in sortedEntries)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _DeckEntryRow(
                words: catalog.words,
                key: ValueKey('corsair_decks_deck_row_${entry.cardId}'),
                entry: entry,
                card: catalog[entry.cardId],
                onAdd: () => cubit.addCard(entry.cardId),
                onRemove: () => cubit.removeCard(entry.cardId),
              ),
            ),
      ],
    );
  }
}

class _LeaderCard extends StatelessWidget {
  const _LeaderCard({
    required this.words,
    required this.leader,
    required this.leaderId,
    required this.onPickLeader,
  });

  final GameWords words;
  final CardDefinition? leader;
  final String leaderId;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 6,
          children: [
            Row(
              spacing: 8,
              children: [
                if (leader case final card?)
                  for (final color in card.colors)
                    CardColorDot(color: color, size: 12),
                Expanded(
                  child: Text(
                    leader?.name ?? 'Unknown ${words.leader} ($leaderId)',
                    style: texts.name,
                    maxLines: 2,
                    overflow: .ellipsis,
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Semantics(
                    identifier: 'corsair_decks_leader_picker',
                    child: RealmButton.outline(
                      key: const ValueKey('corsair_decks_leader_picker'),
                      onPressed: onPickLeader,
                      child: Text('Change ${words.leader}'),
                    ),
                  ),
                ),
              ],
            ),
            if (leader case final card?) ...[
              Text(
                '${card.id} • ${words.life} ${card.life ?? 0} • Power ${card.power ?? 0}'
                ' • ${card.colors.map(cardColorLabel).join(' / ')}',
                style: texts.small.copyWith(color: colors.inkSoft),
              ),
              if (card.effectText.trim().isNotEmpty)
                Text(
                  card.effectText,
                  style: texts.small.copyWith(color: colors.inkSoft),
                  maxLines: 3,
                  overflow: .ellipsis,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegalityBanner extends StatelessWidget {
  const _LegalityBanner({
    required this.state,
    required this.deckSize,
    this.formatName,
  });

  final DeckBuilderReady state;
  final String deckSize;
  final String? formatName;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final legal = state.isLegal;
    final background = legal ? colors.brandSoft : colors.dangerSoft;
    final foreground = legal ? colors.onBrandSoft : colors.onDangerSoft;
    final count = '${state.totalMainDeckCards}/$deckSize';
    final baseLabel = legal
        ? '$count Legal'
        : '$count — '
              '${state.validationIssues.length} issue(s)';
    final heading = formatName == null ? baseLabel : '$baseLabel • $formatName';

    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        key: const ValueKey('corsair_decks_legality_banner'),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 6,
            children: [
              Row(
                spacing: 8,
                children: [
                  Icon(
                    legal ? RealmIcons.checkCircle : RealmIcons.warningCircle,
                    color: foreground,
                  ),
                  Expanded(
                    child: Text(
                      heading,
                      style: texts.name.copyWith(color: foreground),
                    ),
                  ),
                ],
              ),
              for (final issue in state.validationIssues)
                Text(
                  '• ${issue.message}',
                  style: texts.small.copyWith(color: foreground),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeckEntryRow extends StatelessWidget {
  const _DeckEntryRow({
    required this.words,
    required this.entry,
    required this.card,
    required this.onAdd,
    required this.onRemove,
    super.key,
  });

  final GameWords words;
  final DeckEntry entry;
  final CardDefinition? card;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final label = card?.name ?? entry.cardId;
    final what = card?.nameWithId ?? entry.cardId;
    final subtitle = card == null
        ? 'Unknown card'
        : '${card!.id} • Cost ${card!.cost ?? 0} • ${words.cardType(card!.type)}';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            if (card case final def?) ...[
              CardColorDot(color: def.colors.first),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: MergeSemantics(
                child: RealmSelectionArea(
                  child: Column(
                    crossAxisAlignment: .start,
                    mainAxisSize: .min,
                    children: [
                      Text(
                        label,
                        style: texts.body,
                        maxLines: 1,
                        overflow: .ellipsis,
                      ),
                      Text(
                        subtitle,
                        style: texts.small.copyWith(color: colors.inkSoft),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            RealmIconButton(
              key: ValueKey('corsair_decks_deck_remove_${entry.cardId}'),
              tooltip: 'Remove one $what',
              onPressed: onRemove,
              icon: const Icon(RealmIcons.remove),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28),
              child: Text(
                '${entry.count}x',
                textAlign: .center,
                style: texts.label,
              ),
            ),
            RealmIconButton(
              key: ValueKey('corsair_decks_deck_add_${entry.cardId}'),
              tooltip: 'Add one $what',
              onPressed: card != null ? onAdd : null,
              icon: const Icon(RealmIcons.add),
            ),
          ],
        ),
      ),
    );
  }
}
