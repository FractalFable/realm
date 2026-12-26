import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_state.dart';
import 'card_frame.dart';

/// Responsive searchable card library screen with runtime JSON pack import.
///
/// Expects a [CatalogCubit] to be provided above it in the widget tree.
class CatalogScreen extends StatefulWidget {
  /// Creates a [CatalogScreen].
  const CatalogScreen({super.key, this.onCardSelected});

  /// Optional custom handler invoked when a card is tapped.
  ///
  /// When omitted, tapping a card opens [CardDetailSheet.show].
  final void Function(CardDefinition card)? onCardSelected;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openImportDialog(BuildContext context) async {
    final cubit = context.read<CatalogCubit>();
    final jsonText = await showDialog<String>(
      context: context,
      builder: (_) => const _ImportPackDialog(),
    );
    if (jsonText != null) {
      await cubit.importPackJson(jsonText);
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<CatalogCubit, CatalogState>(
        listener: (context, state) {
          if (state is CatalogReady && _searchController.text != state.query) {
            _searchController.value = TextEditingValue(
              text: state.query,
              selection: TextSelection.collapsed(offset: state.query.length),
            );
          }
        },
        builder: (context, state) => switch (state) {
          CatalogLoading() => const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Loading card catalog',
            ),
          ),
          CatalogReady() => _CatalogReadyView(
            state: state,
            searchController: _searchController,
            onImportPressed: () => _openImportDialog(context),
            onCardSelected: widget.onCardSelected,
          ),
        },
      );
}

class _CatalogReadyView extends StatelessWidget {
  const _CatalogReadyView({
    required this.state,
    required this.searchController,
    required this.onImportPressed,
    required this.onCardSelected,
  });

  final CatalogReady state;
  final TextEditingController searchController;
  final Future<void> Function() onImportPressed;
  final void Function(CardDefinition card)? onCardSelected;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final manifest = state.catalog.manifest;
    final totalCount = manifest.cards.length;
    final visibleCount = state.filteredCards.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompactWidth = constraints.maxWidth < 600;
        final horizontalPadding = isCompactWidth ? 12.0 : 20.0;

        return CustomScrollView(
          key: const ValueKey('corsair_catalog_scroll'),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                16,
                horizontalPadding,
                12,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 12,
                  children: [
                    Wrap(
                      alignment: .spaceBetween,
                      crossAxisAlignment: .center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Column(
                          crossAxisAlignment: .start,
                          spacing: 2,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                manifest.name,
                                key: const ValueKey(
                                  'corsair_catalog_pack_name',
                                ),
                                style: textTheme.headlineSmall,
                              ),
                            ),
                            Text(
                              'v${manifest.version} • $visibleCount of '
                              '$totalCount cards • '
                              'Resource: ${manifest.resourceLabel}',
                              key: const ValueKey('corsair_catalog_pack_meta'),
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Semantics(
                              identifier: 'corsair_catalog_import_button',
                              child: FilledButton.icon(
                                key: const ValueKey(
                                  'corsair_catalog_import_button',
                                ),
                                onPressed: onImportPressed,
                                icon: const Icon(Icons.upload_file),
                                label: const Text('Import Card Pack JSON'),
                              ),
                            ),
                            Semantics(
                              identifier: 'corsair_catalog_reset_button',
                              child: OutlinedButton.icon(
                                key: const ValueKey(
                                  'corsair_catalog_reset_button',
                                ),
                                onPressed: state.isBuiltInCatalog
                                    ? null
                                    : cubit.resetToStarter,
                                icon: const Icon(Icons.restart_alt),
                                label: const Text('Reset to Built-in Pack'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (!state.isBuiltInCatalog)
                      Semantics(
                        identifier: 'corsair_catalog_custom_pack_banner',
                        child: DecoratedBox(
                          key: const ValueKey(
                            'corsair_catalog_custom_pack_banner',
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(
                                  Icons.inventory_2_outlined,
                                  color: colorScheme.onSecondaryContainer,
                                ),
                                Expanded(
                                  child: Text(
                                    'Viewing custom pack (${manifest.packId}). '
                                    'Reset to restore the built-in catalog.',
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: colorScheme.onSecondaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (state.importError case final error?)
                      DecoratedBox(
                        key: const ValueKey('corsair_catalog_import_error'),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                          child: Row(
                            spacing: 8,
                            children: [
                              Icon(
                                Icons.error_outline,
                                color: colorScheme.onErrorContainer,
                              ),
                              Expanded(
                                child: Text(
                                  error,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                              Semantics(
                                identifier: 'corsair_catalog_dismiss_error',
                                child: IconButton(
                                  key: const ValueKey(
                                    'corsair_catalog_dismiss_error',
                                  ),
                                  tooltip: 'Dismiss import error',
                                  onPressed: cubit.clearImportError,
                                  icon: Icon(
                                    Icons.close,
                                    color: colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Semantics(
                      identifier: 'corsair_catalog_search_field',
                      child: TextField(
                        key: const ValueKey('corsair_catalog_search_field'),
                        controller: searchController,
                        onChanged: cubit.setSearchQuery,
                        decoration: InputDecoration(
                          labelText: 'Search cards',
                          hintText: 'Name, card ID, or trait',
                          prefixIcon: const Icon(Icons.search),
                          border: const OutlineInputBorder(),
                          suffixIcon: state.query.isNotEmpty
                              ? Semantics(
                                  identifier: 'corsair_catalog_search_clear',
                                  child: IconButton(
                                    key: const ValueKey(
                                      'corsair_catalog_search_clear',
                                    ),
                                    tooltip: 'Clear search query',
                                    onPressed: () => cubit.setSearchQuery(''),
                                    icon: const Icon(Icons.clear),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                    _FilterBar(state: state),
                  ],
                ),
              ),
            ),
            if (state.filteredCards.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: .min,
                      spacing: 12,
                      children: [
                        Text(
                          'No cards match the active filters.',
                          key: const ValueKey('corsair_catalog_empty_message'),
                          style: textTheme.titleMedium,
                          textAlign: .center,
                        ),
                        if (state.hasActiveFilters)
                          Semantics(
                            identifier: 'corsair_catalog_empty_clear_filters',
                            child: OutlinedButton(
                              key: const ValueKey(
                                'corsair_catalog_empty_clear_filters',
                              ),
                              onPressed: cubit.clearFilters,
                              child: const Text('Clear filters'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  0,
                  horizontalPadding,
                  24,
                ),
                sliver: SliverGrid(
                  key: const ValueKey('corsair_catalog_grid'),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final card = state.filteredCards[index];
                    return CorsairCardFrame(
                      key: ValueKey('corsair_catalog_card_${card.id}'),
                      card: card,
                      catalog: state.catalog,
                      compact: isCompactWidth,
                      onTap: () {
                        if (onCardSelected case final handler?) {
                          handler(card);
                        } else {
                          // Modal dialog lifecycle is managed by Navigator.
                          // ignore: discarded_futures
                          CardDetailSheet.show(
                            context,
                            card: card,
                            catalog: state.catalog,
                          );
                        }
                      },
                    );
                  }, childCount: state.filteredCards.length),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: isCompactWidth ? 220 : 270,
                    mainAxisExtent: isCompactWidth ? 240 : 332,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.state});

  final CatalogReady state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        if (state.availablePackIds.length > 1)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: .center,
            children: [
              Text('Pack', style: textTheme.labelLarge),
              for (final packId in state.availablePackIds)
                Semantics(
                  identifier: 'corsair_catalog_pack_$packId',
                  child: FilterChip(
                    key: ValueKey('corsair_catalog_pack_$packId'),
                    label: Text(_packLabel(state.catalog, packId)),
                    selected: state.selectedPackId == packId,
                    onSelected: (selected) =>
                        cubit.setPackFilter(selected ? packId : null),
                  ),
                ),
            ],
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: .center,
          children: [
            Text('Color', style: textTheme.labelLarge),
            for (final color in CardColor.values)
              Semantics(
                identifier: 'corsair_catalog_color_${color.name}',
                child: FilterChip(
                  key: ValueKey('corsair_catalog_color_${color.name}'),
                  label: Text(formatCardColorLabel(color)),
                  selected: state.selectedColor == color,
                  onSelected: (selected) =>
                      cubit.setColorFilter(selected ? color : null),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: .center,
          children: [
            Text('Type', style: textTheme.labelLarge),
            for (final type in CardType.values)
              Semantics(
                identifier: 'corsair_catalog_type_${type.name}',
                child: FilterChip(
                  key: ValueKey('corsair_catalog_type_${type.name}'),
                  label: Text(formatCardTypeLabel(type)),
                  selected: state.selectedType == type,
                  onSelected: (selected) =>
                      cubit.setTypeFilter(selected ? type : null),
                ),
              ),
          ],
        ),
        if (state.availableCosts.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: .center,
            children: [
              Text('Cost', style: textTheme.labelLarge),
              for (final cost in state.availableCosts)
                Semantics(
                  identifier: 'corsair_catalog_cost_$cost',
                  child: FilterChip(
                    key: ValueKey('corsair_catalog_cost_$cost'),
                    label: Text('$cost'),
                    selected: state.selectedCost == cost,
                    onSelected: (selected) =>
                        cubit.setCostFilter(selected ? cost : null),
                  ),
                ),
            ],
          ),
        if (state.availableKeywords.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: .center,
            children: [
              Text('Keyword', style: textTheme.labelLarge),
              for (final keyword in state.availableKeywords)
                Semantics(
                  identifier: 'corsair_catalog_keyword_${keyword.name}',
                  child: FilterChip(
                    key: ValueKey('corsair_catalog_keyword_${keyword.name}'),
                    label: Text(formatCardKeywordLabel(keyword)),
                    selected: state.selectedKeyword == keyword,
                    onSelected: (selected) =>
                        cubit.setKeywordFilter(selected ? keyword : null),
                  ),
                ),
            ],
          ),
        if (state.availableTraits.isNotEmpty)
          SingleChildScrollView(
            key: const ValueKey('corsair_catalog_trait_scroll'),
            scrollDirection: .horizontal,
            child: Row(
              spacing: 8,
              children: [
                Text('Trait', style: textTheme.labelLarge),
                for (final (trait, chipId) in _traitChipEntries(
                  state.availableTraits,
                ))
                  Semantics(
                    identifier: chipId,
                    child: FilterChip(
                      key: ValueKey(chipId),
                      label: Text(trait),
                      selected:
                          state.selectedTrait != null &&
                          state.selectedTrait!.trim().toLowerCase() ==
                              trait.trim().toLowerCase(),
                      onSelected: (selected) =>
                          cubit.setTraitFilter(selected ? trait : null),
                    ),
                  ),
              ],
            ),
          ),
        if (state.hasActiveFilters)
          Semantics(
            identifier: 'corsair_catalog_clear_filters',
            child: TextButton.icon(
              key: const ValueKey('corsair_catalog_clear_filters'),
              onPressed: cubit.clearFilters,
              icon: const Icon(Icons.filter_alt_off),
              label: const Text('Clear all filters'),
            ),
          ),
      ],
    );
  }
}

String _packLabel(CardCatalog catalog, String packId) {
  for (final pack in catalog.packs) {
    if (pack.packId == packId) {
      return pack.name;
    }
  }
  return packId;
}

List<(String, String)> _traitChipEntries(List<String> traits) {
  final seen = <String, int>{};
  final entries = <(String, String)>[];
  for (final trait in traits) {
    final slug = trait
        .trim()
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final base = slug.isEmpty ? 'trait' : slug;
    final count = (seen[base] ?? 0) + 1;
    seen[base] = count;
    final unique = (slug.isEmpty || count > 1) ? '${base}_$count' : base;
    entries.add((trait, 'corsair_catalog_trait_$unique'));
  }
  return entries;
}

class _ImportPackDialog extends StatefulWidget {
  const _ImportPackDialog();

  @override
  State<_ImportPackDialog> createState() => _ImportPackDialogState();
}

class _ImportPackDialogState extends State<_ImportPackDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('corsair_catalog_import_dialog'),
    title: const Text('Import Card Pack JSON'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          const Text(
            'Paste a card pack JSON manifest containing packId, name, '
            'version, and a non-empty cards list.',
          ),
          Semantics(
            identifier: 'corsair_catalog_import_input',
            child: TextField(
              key: const ValueKey('corsair_catalog_import_input'),
              controller: _controller,
              maxLines: 8,
              minLines: 4,
              decoration: const InputDecoration(
                labelText: 'Card pack JSON',
                hintText: '{"packId": "custom-01", "name": "...", ...}',
                border: OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      Semantics(
        identifier: 'corsair_catalog_import_cancel',
        child: TextButton(
          key: const ValueKey('corsair_catalog_import_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ),
      Semantics(
        identifier: 'corsair_catalog_import_confirm',
        child: FilledButton(
          key: const ValueKey('corsair_catalog_import_confirm'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Import Pack'),
        ),
      ),
    ],
  );
}
