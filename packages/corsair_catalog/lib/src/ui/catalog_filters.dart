import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_state.dart';
import 'card_frame.dart';

/// The name, text, and way to turn off each filter of [state] that is on.
List<(String, String, VoidCallback)> activeCatalogFilters(
  CatalogReady state,
  CatalogCubit cubit,
) => [
  if (state.selectedPackId case final packId?)
    (
      'pack',
      state.catalog.packs
              .where((pack) => pack.packId == packId)
              .firstOrNull
              ?.name ??
          packId,
      () => cubit.setPackFilter(null),
    ),
  if (state.selectedColor case final color?)
    ('color', formatCardColorLabel(color), () => cubit.setColorFilter(null)),
  if (state.selectedType case final type?)
    (
      'type',
      state.catalog.words.cardType(type),
      () => cubit.setTypeFilter(null),
    ),
  if (state.selectedCost case final cost?)
    ('cost', 'Cost $cost', () => cubit.setCostFilter(null)),
  if (state.selectedKeyword case final keyword?)
    (
      'keyword',
      state.catalog.words.keyword(keyword),
      () => cubit.setKeywordFilter(null),
    ),
  if (state.selectedTrait case final trait?)
    ('trait', trait, () => cubit.setTraitFilter(null)),
];

/// The filters that are on, to take them away one by one or all at once. With
/// [onOpenFilters], there is a button for the others in front.
class ActiveFilterRow extends StatelessWidget {
  /// Creates an [ActiveFilterRow].
  const ActiveFilterRow({required this.state, super.key, this.onOpenFilters});

  /// What the catalog shows.
  final CatalogReady state;

  /// Opens all filters, or `null` where they are in sight anyway.
  final VoidCallback? onOpenFilters;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();
    final active = activeCatalogFilters(state, cubit);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: .center,
      children: [
        if (onOpenFilters != null)
          Semantics(
            identifier: 'corsair_catalog_filters_button',
            child: RealmButton.soft(
              key: const ValueKey('corsair_catalog_filters_button'),
              onPressed: onOpenFilters,
              icon: const Icon(RealmIcons.sliders),
              child: Text(
                active.isEmpty ? 'Filters' : 'Filters (${active.length})',
              ),
            ),
          ),
        for (final (name, label, clear) in active)
          Semantics(
            identifier: 'corsair_catalog_active_$name',
            child: RealmChip.action(
              key: ValueKey('corsair_catalog_active_$name'),
              onPressed: clear,
              icon: const Icon(RealmIcons.close),
              tooltip: 'Remove this filter',
              child: Text(label),
            ),
          ),
        if (active.isNotEmpty)
          Semantics(
            identifier: 'corsair_catalog_clear_filters',
            child: RealmButton.quiet(
              key: const ValueKey('corsair_catalog_clear_filters'),
              onPressed: cubit.clearFilters,
              icon: const Icon(RealmIcons.funnelX),
              child: const Text('Clear all filters'),
            ),
          ),
      ],
    );
  }
}

/// Opens [filters] as a sheet above the cards that they change.
Future<void> showCatalogFilters(
  BuildContext context, {
  required Widget Function(CatalogReady state) filters,
}) {
  final cubit = context.read<CatalogCubit>();
  return showRealmSheet<void>(
    context: context,
    label: 'Filters',
    scrolls: false,
    builder: (sheetContext) => BlocProvider.value(
      value: cubit,
      child: BlocBuilder<CatalogCubit, CatalogState>(
        builder: (_, state) => state is! CatalogReady
            ? const SizedBox.shrink()
            : Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                      child: filters(state),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Semantics(
                      identifier: 'corsair_catalog_filters_done',
                      child: RealmButton(
                        key: const ValueKey('corsair_catalog_filters_done'),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text(
                          'Show cards (${state.filteredCards.length})',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    ),
  );
}
