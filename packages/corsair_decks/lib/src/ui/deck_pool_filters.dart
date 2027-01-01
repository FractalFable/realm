import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/deck_builder_cubit.dart';
import '../cubit/deck_builder_state.dart';

typedef _ActiveFilter = ({String name, String label, VoidCallback onRemove});

List<_ActiveFilter> _activeFilters(
  DeckBuilderReady state,
  DeckBuilderCubit cubit,
  CardCatalog catalog,
) => [
  if (state.typeFilter case final type?)
    (
      name: 'type',
      label: catalog.words.cardType(type),
      onRemove: () => cubit.setTypeFilter(null),
    ),
  if (state.packFilter case final id?)
    (
      name: 'pack',
      label: catalog.packs.where((p) => p.packId == id).firstOrNull?.name ?? id,
      onRemove: () => cubit.setPackFilter(null),
    ),
  if (state.keywordFilter case final keyword?)
    (
      name: 'keyword',
      label: catalog.words.keyword(keyword),
      onRemove: () => cubit.setKeywordFilter(null),
    ),
  if (state.attributeFilter case final attribute?)
    (
      name: 'attribute',
      label: cardAttributeLabel(attribute),
      onRemove: () => cubit.setAttributeFilter(null),
    ),
];

/// Opens the filters of the card pool, and says how many are on.
class DeckPoolFilterButton extends StatelessWidget {
  /// Creates the button for [state].
  const DeckPoolFilterButton({
    required this.state,
    required this.catalog,
    super.key,
  });

  /// Says which filters are on.
  final DeckBuilderReady state;

  /// Names the packs.
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final count = _activeFilters(state, cubit, catalog).length;
    return NamedButton(
      name: 'corsair_decks_filters_button',
      onPressed: () => showRealmSheet<void>(
        context: context,
        label: 'Filter cards',
        scrolls: false,
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: _FilterSheet(catalog: catalog),
        ),
      ).ignore(),
      icon: RealmIcons.sliders,
      label: count == 0 ? 'Filters' : 'Filters ($count)',
    );
  }
}

/// The filters that are on, each of which goes away with a tap.
class DeckPoolActiveFilters extends StatelessWidget {
  /// Creates the row for [state], which is empty without filters.
  const DeckPoolActiveFilters({
    required this.state,
    required this.catalog,
    super.key,
  });

  /// Says which filters are on.
  final DeckBuilderReady state;

  /// Names the packs.
  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      for (final filter in _activeFilters(
        state,
        context.read<DeckBuilderCubit>(),
        catalog,
      ))
        Semantics(
          identifier: 'corsair_decks_active_${filter.name}',
          child: RealmChip.action(
            key: ValueKey('corsair_decks_active_${filter.name}'),
            icon: const Icon(RealmIcons.close),
            tooltip: 'Remove this filter',
            onPressed: filter.onRemove,
            child: Text(filter.label),
          ),
        ),
    ],
  );
}

class _FilterSheet extends StatelessWidget {
  const _FilterSheet({required this.catalog});

  final CardCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeckBuilderCubit>();
    final texts = context.texts;
    return BlocBuilder<DeckBuilderCubit, DeckBuilderState>(
      builder: (context, state) {
        if (state is! DeckBuilderReady) {
          return const SizedBox.shrink();
        }
        final active = _activeFilters(state, cubit, catalog);
        final keywords = state.availableKeywords(catalog);
        final attributes = state.availableAttributes(catalog);
        final shown = state.filteredPool(catalog).length;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: .start,
            mainAxisSize: .min,
            spacing: 12,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: .start,
                    spacing: 12,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('Filter cards', style: texts.heading),
                      ),
                      _FilterGroup(
                        title: 'Type',
                        name: 'type',
                        allLabel: 'All',
                        selected: state.typeFilter,
                        options: {
                          for (final type in const <CardType>[
                            .character,
                            .event,
                            .stage,
                          ])
                            type: (type.name, catalog.words.cardType(type)),
                        },
                        onSelected: cubit.setTypeFilter,
                      ),
                      if (catalog.packs.length > 1)
                        _FilterGroup(
                          title: 'Set',
                          name: 'pack',
                          allLabel: 'All Sets',
                          selected: state.packFilter,
                          options: {
                            for (final pack in catalog.packs)
                              pack.packId: (pack.packId, pack.name),
                          },
                          onSelected: cubit.setPackFilter,
                        ),
                      if (keywords.isNotEmpty)
                        _FilterGroup(
                          title: 'Keyword',
                          name: 'keyword',
                          allLabel: 'All Keywords',
                          selected: state.keywordFilter,
                          options: {
                            for (final keyword in keywords)
                              keyword: (
                                keyword.name,
                                catalog.words.keyword(keyword),
                              ),
                          },
                          onSelected: cubit.setKeywordFilter,
                        ),
                      if (attributes.isNotEmpty)
                        _FilterGroup(
                          title: 'Attribute',
                          name: 'attribute',
                          allLabel: 'All Attributes',
                          selected: state.attributeFilter,
                          options: {
                            for (final attribute in attributes)
                              attribute: (
                                attribute.name,
                                cardAttributeLabel(attribute),
                              ),
                          },
                          onSelected: cubit.setAttributeFilter,
                        ),
                    ],
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  NamedButton(
                    name: 'corsair_decks_filters_done',
                    kind: RealmButton.new,
                    onPressed: () => Navigator.of(context).pop(),
                    label: 'Show ${counted(shown, 'card')}',
                  ),
                  NamedButton(
                    name: 'corsair_decks_filters_clear',
                    kind: RealmButton.quiet,
                    onPressed: active.isEmpty
                        ? null
                        : () {
                            for (final filter in active) {
                              filter.onRemove();
                            }
                          },
                    label: 'Clear filters',
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FilterGroup<T extends Object> extends StatelessWidget {
  const _FilterGroup({
    required this.title,
    required this.name,
    required this.allLabel,
    required this.selected,
    required this.options,
    required this.onSelected,
  });

  final String title;
  final String name;
  final String allLabel;
  final T? selected;

  /// The end of the identifier and the label of each choice.
  final Map<T, (String, String)> options;
  // ignore: unsafe_variance, as in every control that has a choice
  final void Function(T?) onSelected;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    children: [
      Text(title, style: context.texts.small),
      Wrap(
        key: ValueKey('corsair_decks_${name}_filter_scroll'),
        spacing: 8,
        children: [
          _chip(null, 'all', allLabel),
          for (final MapEntry(:key, value: (id, label)) in options.entries)
            _chip(key, id, label),
        ],
      ),
    ],
  );

  Widget _chip(T? value, String id, String label) => Semantics(
    identifier: 'corsair_decks_${name}_$id',
    child: RealmChip(
      key: ValueKey('corsair_decks_${name}_$id'),
      selected: selected == value,
      onSelected: (isOn) => onSelected(isOn ? value : null),
      child: Text(label),
    ),
  );
}
