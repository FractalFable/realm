import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_state.dart';
import 'card_art.dart';
import 'card_frame.dart';
import 'card_tile.dart';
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
        final isWide = constraints.maxWidth >= 900;
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        // Large letters leave no room for it beside the name.
        final isActionBelow = constraints.maxWidth < 320 * textScale;

        final search = Semantics(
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
                      key: const ValueKey('corsair_catalog_search_clear'),
                      tooltip: 'Clear search query',
                      onPressed: () => cubit.setSearchQuery(''),
                      icon: const Icon(RealmIcons.close),
                    ),
                  )
                : null,
          ),
        );
        final header = Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            16,
            horizontalPadding,
            12,
          ),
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
                            key: const ValueKey('corsair_catalog_pack_name'),
                            maxLines: 1,
                            overflow: .ellipsis,
                            style: isCompactWidth ? texts.name : texts.heading,
                          ),
                        ),
                        Text(
                          visibleCount == totalCount
                              ? '$totalCount cards'
                              : '$visibleCount of $totalCount cards',
                          key: const ValueKey('corsair_catalog_pack_meta'),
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
                    key: const ValueKey('corsair_catalog_custom_pack_banner'),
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
                          Icon(RealmIcons.package, color: colors.onLeafSoft),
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
              if (isWide)
                CatalogToolbar(state: state, search: search)
              else ...[
                search,
                ActiveFilterRow(
                  state: state,
                  onOpenFilters: () => showCatalogFilters(context).ignore(),
                ),
              ],
            ],
          ),
        );
        // In sight while the cards scroll, where that leaves room for them.
        // The size of the window, because a keyboard must not move the search.
        final isPinned =
            isWide && MediaQuery.sizeOf(context).height >= 640 * textScale;

        final cards = CustomScrollView(
          key: const ValueKey('corsair_catalog_scroll'),
          slivers: [
            if (isPinned)
              // For a card that grows under the pointer.
              const SliverToBoxAdapter(child: SizedBox(height: 6))
            else
              SliverToBoxAdapter(child: header),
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
                    return CorsairCardTile(
                      key: ValueKey('corsair_catalog_card_${card.id}'),
                      card: card,
                      catalog: state.catalog,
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
                    maxCrossAxisExtent: math.min(
                      (isCompactWidth ? 220 : 260) * textScale,
                      480,
                    ),
                    childAspectRatio: cardAspectRatio,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                ),
              ),
          ],
        );
        return isPinned
            ? Column(
                crossAxisAlignment: .stretch,
                children: [
                  header,
                  Expanded(child: cards),
                ],
              )
            : cards;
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
