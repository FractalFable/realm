import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_state.dart';
import 'card_frame.dart';
import 'catalog_filters.dart';

/// Responsive searchable card library screen with runtime JSON pack import.
///
/// Expects a [CatalogCubit] to be provided above it in the widget tree.
class CatalogScreen extends StatefulWidget {
  /// Creates a [CatalogScreen].
  const CatalogScreen({
    super.key,
    this.onCardSelected,
    this.headerAction,
    this.cardActions,
  });

  /// Optional custom handler invoked when a card is tapped.
  ///
  /// When omitted, tapping a card opens [CardDetailSheet.show].
  final void Function(CardDefinition card)? onCardSelected;

  /// Beside the name of the pack, such as a way to another page.
  final Widget? headerAction;

  /// What the player can do with a card, shown with its details.
  final Widget Function(CardDefinition card)? cardActions;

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
    final jsonText = await showRealmDialog<String>(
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
            child: RealmSpinner(semanticsLabel: 'Loading card catalog'),
          ),
          CatalogReady() => _CatalogReadyView(
            state: state,
            searchController: _searchController,
            onImportPressed: () => _openImportDialog(context),
            onCardSelected: widget.onCardSelected,
            headerAction: widget.headerAction,
            cardActions: widget.cardActions,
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
    required this.headerAction,
    required this.cardActions,
  });

  final CatalogReady state;
  final TextEditingController searchController;
  final Future<void> Function() onImportPressed;
  final void Function(CardDefinition card)? onCardSelected;
  final Widget? headerAction;
  final Widget Function(CardDefinition card)? cardActions;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final manifest = state.catalog.manifest;
    final totalCount = manifest.cards.length;
    final visibleCount = state.filteredCards.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompactWidth = constraints.maxWidth < 600;
        final horizontalPadding = isCompactWidth ? 12.0 : 20.0;
        final hasPanel = constraints.maxWidth >= 900;
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        // Large letters leave no room for it beside the name.
        final isActionBelow = constraints.maxWidth < 320 * textScale;

        final cards = CustomScrollView(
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
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  manifest.name,
                                  key: const ValueKey(
                                    'corsair_catalog_pack_name',
                                  ),
                                  maxLines: 1,
                                  overflow: .ellipsis,
                                  style: isCompactWidth
                                      ? texts.name
                                      : texts.heading,
                                ),
                              ),
                              Text(
                                '$visibleCount of $totalCount cards • '
                                'v${manifest.version} • '
                                'Resource: ${manifest.resourceLabel}',
                                key: const ValueKey(
                                  'corsair_catalog_pack_meta',
                                ),
                                style: texts.small,
                              ),
                            ],
                          ),
                        ),
                        if (!isActionBelow) ?headerAction,
                        _buildPackMenu(cubit),
                      ],
                    ),
                    if (isActionBelow) ?headerAction,
                    if (state.isImported)
                      Semantics(
                        identifier: 'corsair_catalog_custom_pack_banner',
                        child: DecoratedBox(
                          key: const ValueKey(
                            'corsair_catalog_custom_pack_banner',
                          ),
                          decoration: BoxDecoration(
                            color: colors.leafSoft,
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
                                  RealmIcons.package,
                                  color: colors.onLeafSoft,
                                ),
                                Expanded(
                                  child: Text(
                                    'Viewing custom pack (${manifest.packId}). '
                                    'Reset to go back to the cards you started with.',
                                    style: texts.body.copyWith(
                                      color: colors.onLeafSoft,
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
                          color: colors.dangerSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                          child: Row(
                            spacing: 8,
                            children: [
                              Icon(
                                RealmIcons.warningCircle,
                                color: colors.onDangerSoft,
                              ),
                              Expanded(
                                child: Text(
                                  error,
                                  style: texts.body.copyWith(
                                    color: colors.onDangerSoft,
                                  ),
                                ),
                              ),
                              Semantics(
                                identifier: 'corsair_catalog_dismiss_error',
                                child: RealmIconButton(
                                  key: const ValueKey(
                                    'corsair_catalog_dismiss_error',
                                  ),
                                  tooltip: 'Dismiss import error',
                                  onPressed: cubit.clearImportError,
                                  icon: Icon(
                                    RealmIcons.close,
                                    color: colors.onDangerSoft,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    Semantics(
                      identifier: 'corsair_catalog_search_field',
                      child: RealmTextField(
                        key: const ValueKey('corsair_catalog_search_field'),
                        controller: searchController,
                        onChanged: cubit.setSearchQuery,
                        label: 'Search cards',
                        hint: 'Name, card ID, or trait',
                        prefix: const Icon(RealmIcons.search),
                        suffix: state.query.isNotEmpty
                            ? Semantics(
                                identifier: 'corsair_catalog_search_clear',
                                child: RealmIconButton(
                                  key: const ValueKey(
                                    'corsair_catalog_search_clear',
                                  ),
                                  tooltip: 'Clear search query',
                                  onPressed: () => cubit.setSearchQuery(''),
                                  icon: const Icon(RealmIcons.close),
                                ),
                              )
                            : null,
                      ),
                    ),
                    ActiveFilterRow(
                      state: state,
                      onOpenFilters: hasPanel
                          ? null
                          : () => showCatalogFilters(
                              context,
                              filters: (state) => _FilterBar(state: state),
                            ).ignore(),
                    ),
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
                          style: texts.name,
                          textAlign: .center,
                        ),
                        if (state.hasActiveFilters)
                          Semantics(
                            identifier: 'corsair_catalog_empty_clear_filters',
                            child: RealmButton.outline(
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
                            actions: cardActions?.call(card),
                          );
                        }
                      },
                    );
                  }, childCount: state.filteredCards.length),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    // Larger letters need cards that grow with them.
                    maxCrossAxisExtent:
                        (isCompactWidth ? 220 : 250) * textScale,
                    mainAxisExtent: (isCompactWidth ? 248 : 332) * textScale,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                ),
              ),
          ],
        );
        if (!hasPanel) {
          return cards;
        }
        return Row(
          crossAxisAlignment: .stretch,
          children: [
            SizedBox(
              width: 296,
              child: SingleChildScrollView(
                key: const ValueKey('corsair_catalog_filter_panel'),
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 20),
                child: _FilterBar(state: state),
              ),
            ),
            const RealmDivider.vertical(),
            Expanded(child: cards),
          ],
        );
      },
    );
  }

  /// What people can do with all of the cards. Most never need it.
  Widget _buildPackMenu(CatalogCubit cubit) => Semantics(
    identifier: 'corsair_catalog_pack_menu',
    child: RealmMenuButton<VoidCallback>(
      key: const ValueKey('corsair_catalog_pack_menu'),
      tooltip: 'Card pack options',
      onSelected: (action) => action(),
      options: [
        RealmOption(
          key: const ValueKey('corsair_catalog_import_button'),
          identifier: 'corsair_catalog_import_button',
          icon: const Icon(RealmIcons.fileArrowUp),
          value: onImportPressed,
          child: const Text('Import Card Pack JSON'),
        ),
        RealmOption(
          key: const ValueKey('corsair_catalog_reset_button'),
          identifier: 'corsair_catalog_reset_button',
          icon: const Icon(RealmIcons.arrowCounterClockwise),
          value: cubit.resetToStarter,
          isEnabled: state.isImported,
          child: const Text('Reset to Starting Cards'),
        ),
      ],
    ),
  );
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.state});

  final CatalogReady state;

  /// On a line of its own, above the chips.
  static Widget _label(BuildContext context, String text) => SizedBox(
    width: double.infinity,
    child: Text(text, style: context.texts.label),
  );

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();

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
              _label(context, 'Pack'),
              for (final packId in state.availablePackIds)
                Semantics(
                  identifier: 'corsair_catalog_pack_$packId',
                  child: RealmChip(
                    key: ValueKey('corsair_catalog_pack_$packId'),
                    selected: state.selectedPackId == packId,
                    onSelected: (selected) =>
                        cubit.setPackFilter(selected ? packId : null),
                    child: Text(_packLabel(state.catalog, packId)),
                  ),
                ),
            ],
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: .center,
          children: [
            _label(context, 'Color'),
            for (final color in CardColor.values)
              Semantics(
                identifier: 'corsair_catalog_color_${color.name}',
                child: RealmChip(
                  key: ValueKey('corsair_catalog_color_${color.name}'),
                  selected: state.selectedColor == color,
                  onSelected: (selected) =>
                      cubit.setColorFilter(selected ? color : null),
                  child: Text(formatCardColorLabel(color)),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: .center,
          children: [
            _label(context, 'Type'),
            for (final type in CardType.values)
              Semantics(
                identifier: 'corsair_catalog_type_${type.name}',
                child: RealmChip(
                  key: ValueKey('corsair_catalog_type_${type.name}'),
                  selected: state.selectedType == type,
                  onSelected: (selected) =>
                      cubit.setTypeFilter(selected ? type : null),
                  child: Text(state.catalog.words.cardType(type)),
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
              _label(context, 'Cost'),
              for (final cost in state.availableCosts)
                Semantics(
                  identifier: 'corsair_catalog_cost_$cost',
                  child: RealmChip(
                    key: ValueKey('corsair_catalog_cost_$cost'),
                    selected: state.selectedCost == cost,
                    onSelected: (selected) =>
                        cubit.setCostFilter(selected ? cost : null),
                    child: Text('$cost'),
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
              _label(context, 'Keyword'),
              for (final keyword in state.availableKeywords)
                Semantics(
                  identifier: 'corsair_catalog_keyword_${keyword.name}',
                  child: RealmChip(
                    key: ValueKey('corsair_catalog_keyword_${keyword.name}'),
                    selected: state.selectedKeyword == keyword,
                    onSelected: (selected) =>
                        cubit.setKeywordFilter(selected ? keyword : null),
                    child: Text(state.catalog.words.keyword(keyword)),
                  ),
                ),
            ],
          ),
        if (state.availableTraits.isNotEmpty)
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _label(context, 'Trait'),
                for (final (trait, chipId) in _traitChipEntries(
                  state.availableTraits,
                ))
                  Semantics(
                    identifier: chipId,
                    child: RealmChip(
                      key: ValueKey(chipId),
                      selected:
                          state.selectedTrait != null &&
                          state.selectedTrait!.trim().toLowerCase() ==
                              trait.trim().toLowerCase(),
                      onSelected: (selected) =>
                          cubit.setTraitFilter(selected ? trait : null),
                      child: Text(trait),
                    ),
                  ),
              ],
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
  Widget build(BuildContext context) => RealmDialog(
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
            child: RealmTextField(
              key: const ValueKey('corsair_catalog_import_input'),
              controller: _controller,
              maxLines: 8,
              minLines: 4,
              label: 'Card pack JSON',
              hint: '{"packId": "custom-01", "name": "...", ...}',
            ),
          ),
        ],
      ),
    ),
    actions: [
      Semantics(
        identifier: 'corsair_catalog_import_cancel',
        child: RealmButton.quiet(
          key: const ValueKey('corsair_catalog_import_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ),
      Semantics(
        identifier: 'corsair_catalog_import_confirm',
        child: RealmButton(
          key: const ValueKey('corsair_catalog_import_confirm'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Import Pack'),
        ),
      ),
    ],
  );
}
