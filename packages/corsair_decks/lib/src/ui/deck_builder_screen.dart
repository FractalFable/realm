import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/deck_builder_cubit.dart';
import '../cubit/deck_builder_state.dart';
import 'cost_curve_chart.dart';
import 'deck_card_tile.dart';
import 'deck_color_visuals.dart';
import 'deck_dialogs.dart';
import 'deck_stats_panel.dart';
import 'opening_hand_dialog.dart';

/// Material 3 expanded layout breakpoint width (logical pixels).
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
    this.onPlaySolo,
    this.onSelectForOnline,
  });

  /// Active card catalog used to browse cards and resolve metadata.
  final CardCatalog catalog;

  /// Invoked when the player taps "Play Solo" with a legal deck.
  final void Function(DeckList deck)? onPlaySolo;

  /// Optional callback invoked when the player selects a saved legal deck for
  /// online play.
  final void Function(SavedDeckDto deck)? onSelectForOnline;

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
    final color = await showNewDeckDialog(context);
    if (!context.mounted || color == null) {
      return;
    }
    context.read<DeckBuilderCubit>().createNewDeck(color);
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
    await showImportExportDialog(
      context,
      initialText: cubit.exportToText(),
      initialShareCode: cubit.exportShareCode(),
      onImport: cubit.importFromText,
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
            child: CircularProgressIndicator(semanticsLabel: 'Loading decks'),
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
          return Column(
            crossAxisAlignment: .stretch,
            children: [
              _HeaderBar(
                catalog: widget.catalog,
                state: state,
                onNewDeck: () => _handleNewDeck(context),
                onClone: context.read<DeckBuilderCubit>().cloneCurrentDeck,
                onTestHand: () => _handleTestHand(context, state),
                onImportExport: () => _handleImportExport(context),
                onSave: context.read<DeckBuilderCubit>().saveActiveDeck,
                onDelete: context.read<DeckBuilderCubit>().deleteActiveDeck,
                onPlaySolo: widget.onPlaySolo,
                onSelectForOnline: widget.onSelectForOnline,
              ),
              if (state.statusMessage case final message?)
                _StatusBanner(message: message),
              const Divider(height: 1),
              Expanded(
                child: isExpanded
                    ? _ExpandedBody(
                        key: const ValueKey('corsair_decks_expanded_layout'),
                        catalog: widget.catalog,
                        state: state,
                        nameController: _nameController,
                        searchController: _searchController,
                        onPickLeader: () =>
                            _handlePickLeader(context, state.leaderId),
                      )
                    : _CompactBody(
                        key: const ValueKey('corsair_decks_compact_layout'),
                        catalog: widget.catalog,
                        state: state,
                        nameController: _nameController,
                        searchController: _searchController,
                        onPickLeader: () =>
                            _handlePickLeader(context, state.leaderId),
                      ),
              ),
            ],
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
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(
              'Could not load decks.',
              style: textTheme.titleMedium,
              textAlign: .center,
            ),
            Text(message, style: textTheme.bodyMedium, textAlign: .center),
            Semantics(
              identifier: 'corsair_decks_retry_button',
              child: FilledButton(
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

class _HeaderBar extends StatelessWidget {
  const _HeaderBar({
    required this.catalog,
    required this.state,
    required this.onNewDeck,
    required this.onClone,
    required this.onTestHand,
    required this.onImportExport,
    required this.onSave,
    required this.onDelete,
    required this.onPlaySolo,
    required this.onSelectForOnline,
  });

  final CardCatalog catalog;
  final DeckBuilderReady state;
  final VoidCallback onNewDeck;
  final VoidCallback onClone;
  final VoidCallback onTestHand;
  final VoidCallback onImportExport;
  final VoidCallback onSave;
  final VoidCallback onDelete;
  final void Function(DeckList deck)? onPlaySolo;
  final void Function(SavedDeckDto deck)? onSelectForOnline;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final colorScheme = Theme.of(context).colorScheme;
    final activeFormat = state.selectedFormat(catalog);
    final savedActive = state.activeSavedDeck;
    final canPlaySolo = onPlaySolo != null && state.isLegal;
    final canSelectOnline =
        onSelectForOnline != null && state.isLegal && savedActive != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          SingleChildScrollView(
            key: const ValueKey('corsair_decks_selector_strip'),
            scrollDirection: .horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final deck in state.decks)
                  Builder(
                    builder: (context) {
                      final isDeckLegal = validateDeck(
                        DeckList(
                          name: deck.name,
                          leaderId: deck.leaderId,
                          mainDeck: deck.mainDeck,
                        ),
                        catalog,
                        format: activeFormat,
                      ).isEmpty;
                      return Semantics(
                        identifier: 'corsair_decks_deck_chip_${deck.id}',
                        child: ChoiceChip(
                          key: ValueKey('corsair_decks_deck_chip_${deck.id}'),
                          avatar: Icon(
                            isDeckLegal
                                ? Icons.check_circle_outline
                                : Icons.error_outline,
                            size: 16,
                            color: isDeckLegal
                                ? colorScheme.primary
                                : colorScheme.error,
                            semanticLabel: isDeckLegal ? 'Legal' : 'Illegal',
                          ),
                          label: Text(deck.name),
                          selected: state.activeDeckId == deck.id,
                          onSelected: (_) => cubit.selectDeck(deck),
                        ),
                      );
                    },
                  ),
                if (state.activeDeckId == null)
                  ChoiceChip(
                    key: const ValueKey('corsair_decks_unsaved_chip'),
                    label: Text(
                      state.draftName.trim().isEmpty
                          ? 'Unsaved Deck'
                          : '${state.draftName.trim()} (Draft)',
                    ),
                    selected: true,
                    onSelected: (_) {},
                  ),
              ],
            ),
          ),
          SingleChildScrollView(
            key: const ValueKey('corsair_decks_format_picker'),
            scrollDirection: .horizontal,
            child: Row(
              spacing: 8,
              children: [
                Semantics(
                  identifier: 'corsair_decks_format_all',
                  child: ChoiceChip(
                    key: const ValueKey('corsair_decks_format_all'),
                    label: const Text('All Packs'),
                    selected: state.selectedFormatId == null,
                    onSelected: (_) => cubit.setFormat(null),
                  ),
                ),
                for (final format in catalog.formats)
                  Semantics(
                    identifier: 'corsair_decks_format_${format.id}',
                    child: ChoiceChip(
                      key: ValueKey('corsair_decks_format_${format.id}'),
                      label: Text(format.name),
                      selected: state.selectedFormatId == format.id,
                      onSelected: (_) => cubit.setFormat(format.id),
                    ),
                  ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: .center,
            children: [
              Semantics(
                identifier: 'corsair_decks_new_button',
                child: OutlinedButton.icon(
                  key: const ValueKey('corsair_decks_new_button'),
                  onPressed: state.isSaving ? null : onNewDeck,
                  icon: const Icon(Icons.add),
                  label: const Text('New Deck'),
                ),
              ),
              Semantics(
                identifier: 'corsair_decks_clone_button',
                child: OutlinedButton.icon(
                  key: const ValueKey('corsair_decks_clone_button'),
                  onPressed: state.isSaving ? null : onClone,
                  icon: const Icon(Icons.copy_outlined),
                  label: const Text('Clone'),
                ),
              ),
              Semantics(
                identifier: 'corsair_decks_test_hand_button',
                child: OutlinedButton.icon(
                  key: const ValueKey('corsair_decks_test_hand_button'),
                  onPressed: state.isSaving ? null : onTestHand,
                  icon: const Icon(Icons.style_outlined),
                  label: const Text('Test Hand'),
                ),
              ),
              Semantics(
                identifier: 'corsair_decks_import_export_button',
                child: OutlinedButton.icon(
                  key: const ValueKey('corsair_decks_import_export_button'),
                  onPressed: state.isSaving ? null : onImportExport,
                  icon: const Icon(Icons.import_export),
                  label: const Text('Import / Export'),
                ),
              ),
              Semantics(
                identifier: 'corsair_decks_save_button',
                child: FilledButton.tonalIcon(
                  key: const ValueKey('corsair_decks_save_button'),
                  onPressed: state.isSaving ? null : onSave,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(state.isSaving ? 'Saving...' : 'Save'),
                ),
              ),
              Semantics(
                identifier: 'corsair_decks_delete_button',
                child: TextButton.icon(
                  key: const ValueKey('corsair_decks_delete_button'),
                  onPressed: state.isSaving ? null : onDelete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Delete'),
                ),
              ),
              Semantics(
                identifier: 'corsair_decks_play_solo_button',
                child: FilledButton.icon(
                  key: const ValueKey('corsair_decks_play_solo_button'),
                  onPressed: canPlaySolo
                      ? () => onPlaySolo!(state.toDeckList())
                      : null,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Play Solo'),
                ),
              ),
              if (onSelectForOnline != null)
                Semantics(
                  identifier: 'corsair_decks_select_online_button',
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('corsair_decks_select_online_button'),
                    onPressed: canSelectOnline
                        ? () => onSelectForOnline!(savedActive)
                        : null,
                    icon: const Icon(Icons.public),
                    label: const Text('Use Online'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: ColoredBox(
        color: colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            message,
            key: const ValueKey('corsair_decks_status_message'),
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSecondaryContainer,
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactBody extends StatelessWidget {
  const _CompactBody({
    required this.catalog,
    required this.state,
    required this.nameController,
    required this.searchController,
    required this.onPickLeader,
    super.key,
  });

  final CardCatalog catalog;
  final DeckBuilderReady state;
  final TextEditingController nameController;
  final TextEditingController searchController;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(
          tabs: [
            const Tab(
              key: ValueKey('corsair_decks_tab_cards'),
              text: 'Card Pool',
            ),
            Semantics(
              identifier: 'corsair_decks_tab_deck',
              child: Tab(
                key: const ValueKey('corsair_decks_tab_deck'),
                text:
                    'Deck (${state.totalMainDeckCards}/$mainDeckRequiredSize)',
              ),
            ),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _CardPoolPane(
                catalog: catalog,
                state: state,
                searchController: searchController,
              ),
              _DeckPanelPane(
                catalog: catalog,
                state: state,
                nameController: nameController,
                onPickLeader: onPickLeader,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ExpandedBody extends StatelessWidget {
  const _ExpandedBody({
    required this.catalog,
    required this.state,
    required this.nameController,
    required this.searchController,
    required this.onPickLeader,
    super.key,
  });

  final CardCatalog catalog;
  final DeckBuilderReady state;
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
          catalog: catalog,
          state: state,
          searchController: searchController,
        ),
      ),
      const VerticalDivider(width: 1),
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
    required this.catalog,
    required this.state,
    required this.searchController,
  });

  final CardCatalog catalog;
  final DeckBuilderReady state;
  final TextEditingController searchController;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final pool = state.filteredPool(catalog);
    final leader = catalog[state.leaderId];
    final colorSummary = leader == null
        ? 'All colors'
        : leader.colors.map(cardColorLabel).join(' / ');

    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Wrap(
                alignment: .spaceBetween,
                crossAxisAlignment: .center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Semantics(
                    header: true,
                    child: Text('Card Pool', style: textTheme.titleMedium),
                  ),
                  Text(
                    'Leader colors: $colorSummary',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              TextField(
                key: const ValueKey('corsair_decks_search_field'),
                controller: searchController,
                onChanged: cubit.setSearchQuery,
                decoration: InputDecoration(
                  labelText: 'Search cards',
                  hintText: 'Name, ID, trait, or effect',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: state.searchQuery.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey('corsair_decks_clear_search'),
                          tooltip: 'Clear search',
                          onPressed: () {
                            searchController.clear();
                            cubit.setSearchQuery('');
                          },
                          icon: const Icon(Icons.clear),
                        ),
                  border: const OutlineInputBorder(),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilterChip(
                    key: const ValueKey('corsair_decks_type_all'),
                    label: const Text('All'),
                    selected: state.typeFilter == null,
                    onSelected: (_) => cubit.setTypeFilter(null),
                  ),
                  for (final type in const [
                    CardType.character,
                    CardType.event,
                    CardType.stage,
                  ])
                    FilterChip(
                      key: ValueKey('corsair_decks_type_${type.name}'),
                      label: Text(cardTypeLabel(type)),
                      selected: state.typeFilter == type,
                      onSelected: (selected) =>
                          cubit.setTypeFilter(selected ? type : null),
                    ),
                ],
              ),
              if (catalog.packs.length > 1)
                _buildPoolChipRow(
                  scrollKey: 'corsair_decks_pack_filter_scroll',
                  allId: 'corsair_decks_pack_all',
                  allLabel: 'All Sets',
                  selectedValue: state.packFilter,
                  options: [
                    for (final pack in catalog.packs)
                      (
                        pack.packId,
                        'corsair_decks_pack_${pack.packId}',
                        pack.name,
                      ),
                  ],
                  onSelected: cubit.setPackFilter,
                ),
              if (state.availableKeywords(catalog) case final keywords
                  when keywords.isNotEmpty)
                _buildPoolChipRow(
                  scrollKey: 'corsair_decks_keyword_filter_scroll',
                  allId: 'corsair_decks_keyword_all',
                  allLabel: 'All Keywords',
                  selectedValue: state.keywordFilter,
                  options: [
                    for (final kw in keywords)
                      (
                        kw,
                        'corsair_decks_keyword_${kw.name}',
                        cardKeywordLabel(kw),
                      ),
                  ],
                  onSelected: cubit.setKeywordFilter,
                ),
            ],
          ),
        ),
        Expanded(
          child: pool.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No cards match the active filters.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      textAlign: .center,
                    ),
                  ),
                )
              : ListView.separated(
                  key: const ValueKey('corsair_decks_pool_list'),
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: pool.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final card = pool[index];
                    return DeckCardTile(
                      key: ValueKey('corsair_decks_pool_tile_${card.id}'),
                      card: card,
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
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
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
        Semantics(
          header: true,
          child: Text('Active Deck', style: textTheme.titleMedium),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('corsair_decks_name_field'),
          controller: nameController,
          onChanged: cubit.setDeckName,
          decoration: const InputDecoration(
            labelText: 'Deck Name',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        _LeaderCard(
          leader: leader,
          leaderId: state.leaderId,
          onPickLeader: onPickLeader,
        ),
        const SizedBox(height: 12),
        _LegalityBanner(state: state, formatName: activeFormat?.name),
        const SizedBox(height: 12),
        DeckCostCurveChart(
          key: const ValueKey('corsair_decks_cost_curve'),
          costCounts: state.costCurve(catalog),
          totalCards: state.totalMainDeckCards,
        ),
        const SizedBox(height: 12),
        DeckStatsPanel(
          key: const ValueKey('corsair_decks_stats_panel'),
          stats: computeDeckStats(state.entries, catalog),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            'Main Deck (${state.totalMainDeckCards}/$mainDeckRequiredSize)',
            style: textTheme.titleSmall,
          ),
        ),
        const SizedBox(height: 8),
        if (sortedEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'Add cards from the Card Pool to build your deck.',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final entry in sortedEntries)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _DeckEntryRow(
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
    required this.leader,
    required this.leaderId,
    required this.onPickLeader,
  });

  final CardDefinition? leader;
  final String leaderId;
  final VoidCallback onPickLeader;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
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
                    leader?.name ?? 'Unknown Leader ($leaderId)',
                    style: textTheme.titleSmall,
                    maxLines: 1,
                    overflow: .ellipsis,
                  ),
                ),
                Semantics(
                  identifier: 'corsair_decks_leader_picker',
                  child: OutlinedButton(
                    key: const ValueKey('corsair_decks_leader_picker'),
                    onPressed: onPickLeader,
                    child: const Text('Change Leader'),
                  ),
                ),
              ],
            ),
            if (leader case final card?) ...[
              Text(
                '${card.id} • Life ${card.life ?? 0} • Power ${card.power ?? 0}'
                ' • ${card.colors.map(cardColorLabel).join(' / ')}',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (card.effectText.trim().isNotEmpty)
                Text(
                  card.effectText,
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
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
  const _LegalityBanner({required this.state, this.formatName});

  final DeckBuilderReady state;
  final String? formatName;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final legal = state.isLegal;
    final background = legal
        ? colorScheme.primaryContainer
        : colorScheme.errorContainer;
    final foreground = legal
        ? colorScheme.onPrimaryContainer
        : colorScheme.onErrorContainer;
    final baseLabel = legal
        ? '${state.totalMainDeckCards}/$mainDeckRequiredSize Legal'
        : '${state.totalMainDeckCards}/$mainDeckRequiredSize — '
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
                    legal ? Icons.check_circle_outline : Icons.error_outline,
                    color: foreground,
                  ),
                  Expanded(
                    child: Text(
                      heading,
                      style: textTheme.titleSmall?.copyWith(color: foreground),
                    ),
                  ),
                ],
              ),
              for (final issue in state.validationIssues)
                Text(
                  '• ${issue.message}',
                  style: textTheme.bodySmall?.copyWith(color: foreground),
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
    required this.entry,
    required this.card,
    required this.onAdd,
    required this.onRemove,
    super.key,
  });

  final DeckEntry entry;
  final CardDefinition? card;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final label = card?.name ?? entry.cardId;
    final subtitle = card == null
        ? 'Unknown card'
        : '${card!.id} • Cost ${card!.cost ?? 0} • ${cardTypeLabel(card!.type)}';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colorScheme.outlineVariant),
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
                child: Column(
                  crossAxisAlignment: .start,
                  mainAxisSize: .min,
                  children: [
                    Text(
                      label,
                      style: textTheme.bodyMedium,
                      maxLines: 1,
                      overflow: .ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              key: ValueKey('corsair_decks_deck_remove_${entry.cardId}'),
              tooltip: 'Remove one $label',
              onPressed: onRemove,
              icon: const Icon(Icons.remove),
            ),
            SizedBox(
              width: 28,
              child: Text(
                '${entry.count}x',
                textAlign: .center,
                style: textTheme.labelLarge,
              ),
            ),
            IconButton(
              key: ValueKey('corsair_decks_deck_add_${entry.cardId}'),
              tooltip: 'Add one $label',
              onPressed: card != null ? onAdd : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _buildPoolChipRow<T>({
  required String scrollKey,
  required String allId,
  required String allLabel,
  required T? selectedValue,
  required List<(T, String, String)> options,
  required void Function(T?) onSelected,
}) => SingleChildScrollView(
  key: ValueKey(scrollKey),
  scrollDirection: .horizontal,
  child: Row(
    spacing: 8,
    children: [
      Semantics(
        identifier: allId,
        child: FilterChip(
          key: ValueKey(allId),
          label: Text(allLabel),
          selected: selectedValue == null,
          onSelected: (_) => onSelected(null),
        ),
      ),
      for (final (value, id, label) in options)
        Semantics(
          identifier: id,
          child: FilterChip(
            key: ValueKey(id),
            label: Text(label),
            selected: selectedValue == value,
            onSelected: (selected) => onSelected(selected ? value : null),
          ),
        ),
    ],
  ),
);
