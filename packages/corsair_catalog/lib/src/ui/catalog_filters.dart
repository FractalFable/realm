import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/catalog_cubit.dart';
import '../cubit/catalog_state.dart';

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
    ('color', cardColorLabel(color), () => cubit.setColorFilter(null)),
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
  if (state.selectedAttribute case final attribute?)
    (
      'attribute',
      cardAttributeLabel(attribute),
      () => cubit.setAttributeFilter(null),
    ),
  if (state.selectedTrait case final trait?)
    ('trait', trait, () => cubit.setTraitFilter(null)),
];

/// A button for all filters, and those that are on, to take them away one by
/// one or all at once.
class ActiveFilterRow extends StatelessWidget {
  /// Creates an [ActiveFilterRow].
  const ActiveFilterRow({
    required this.state,
    required this.onOpenFilters,
    super.key,
  });

  /// What the catalog shows.
  final CatalogReady state;

  /// Opens all filters.
  final VoidCallback onOpenFilters;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();
    final active = activeCatalogFilters(state, cubit);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: .center,
      children: [
        NamedButton(
          name: 'corsair_catalog_filters_button',
          kind: RealmButton.soft,
          onPressed: onOpenFilters,
          icon: RealmIcons.sliders,
          label: active.isEmpty ? 'Filters' : 'Filters (${active.length})',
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
        if (active.isNotEmpty) const _ClearFilters(),
      ],
    );
  }
}

/// Opens all filters as a sheet above the cards that they change.
Future<void> showCatalogFilters(BuildContext context) {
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
                      child: _FilterGroups(state: state),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: NamedButton(
                      name: 'corsair_catalog_filters_done',
                      kind: RealmButton.new,
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      label: 'Show cards (${state.filteredCards.length})',
                    ),
                  ),
                ],
              ),
      ),
    ),
  );
}

class const _ClearFilters() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => NamedButton(
    name: 'corsair_catalog_clear_filters',
    kind: RealmButton.quiet,
    onPressed: context.read<CatalogCubit>().clearFilters,
    icon: RealmIcons.funnelX,
    label: 'Clear all',
  );
}

/// One choice of a filter: what it stands for, the end of its identifier, and
/// its name.
typedef _Choice<T> = (T value, String id, String label);

List<_Choice<String>> _packs(CatalogReady state) => [
  for (final id in state.availablePackIds)
    (
      id,
      'pack_$id',
      state.catalog.packs
              .where((pack) => pack.packId == id)
              .firstOrNull
              ?.name ??
          id,
    ),
];

List<_Choice<int>> _costs(CatalogReady state) => [
  for (final cost in state.availableCosts) (cost, 'cost_$cost', '$cost'),
];

List<_Choice<CardKeyword>> _keywords(CatalogReady state) => [
  for (final keyword in state.availableKeywords)
    (keyword, 'keyword_${keyword.name}', state.catalog.words.keyword(keyword)),
];

List<_Choice<CardAttribute>> _attributes(CatalogReady state) => [
  for (final attribute in state.availableAttributes)
    (attribute, 'attribute_${attribute.name}', cardAttributeLabel(attribute)),
];

List<_Choice<String>> _traits(CatalogReady state) {
  final taken = <String>{};
  final choices = <_Choice<String>>[];
  for (final trait in state.availableTraits) {
    final slug = trait
        .trim()
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    var unique = slug.isEmpty ? 'trait_1' : slug;
    for (var n = 2; !taken.add(unique); n++) {
      unique = '${slug.isEmpty ? 'trait' : slug}_$n';
    }
    choices.add((trait, 'trait_$unique', trait));
  }
  return choices;
}

/// The one of [state]'s traits that is chosen, as it is spelled there.
String? _chosenTrait(CatalogReady state) {
  final chosen = state.selectedTrait?.trim().toLowerCase();
  return state.availableTraits
      .where((trait) => trait.toLowerCase() == chosen)
      .firstOrNull;
}

/// The options of a menu for [choices], after one that chooses nothing.
List<RealmOption<T?>> _options<T>(
  String name,
  String noneLabel,
  List<_Choice<T>> choices,
) => [
  RealmOption(
    key: ValueKey('corsair_catalog_any_$name'),
    identifier: 'corsair_catalog_any_$name',
    value: null,
    child: Text(noneLabel),
  ),
  for (final (value, id, label) in choices)
    RealmOption(
      key: ValueKey('corsair_catalog_$id'),
      identifier: 'corsair_catalog_$id',
      value: value,
      child: Text(label),
    ),
];

/// The search and all filters in one line above the cards, or in a few where
/// one is too short.
class const CatalogToolbar({
  /// What the catalog shows.
  required final CatalogReady state,

  /// The field to search in.
  required final Widget search,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();
    final words = state.catalog.words;
    return Wrap(
      spacing: 20,
      runSpacing: 4,
      crossAxisAlignment: .center,
      children: [
        SizedBox(width: 400, child: search),
        Wrap(
          children: [
            for (final color in CardColor.values)
              _ColorGem(
                color: color,
                isSelected: state.selectedColor == color,
                onSelected: (isOn) => cubit.setColorFilter(isOn ? color : null),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final type in CardType.values)
              _chip(
                (type, 'type_${type.name}', words.cardType(type)),
                state.selectedType,
                cubit.setTypeFilter,
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            if (state.availablePackIds.length > 1)
              _FilterMenu(
                name: 'pack',
                label: 'Pack',
                noneLabel: 'All packs',
                choices: _packs(state),
                selected: state.selectedPackId,
                onSelected: cubit.setPackFilter,
              ),
            if (state.availableCosts.isNotEmpty)
              _FilterMenu(
                name: 'cost',
                label: 'Cost',
                noneLabel: 'Any cost',
                chosenLabel: (cost) => 'Cost $cost',
                choices: _costs(state),
                selected: state.selectedCost,
                onSelected: cubit.setCostFilter,
              ),
            if (state.availableKeywords.isNotEmpty)
              _FilterMenu(
                name: 'keyword',
                label: 'Keyword',
                noneLabel: 'Any keyword',
                choices: _keywords(state),
                selected: state.selectedKeyword,
                onSelected: cubit.setKeywordFilter,
              ),
            if (state.availableAttributes.isNotEmpty)
              _FilterMenu(
                name: 'attribute',
                label: 'Attribute',
                noneLabel: 'Any attribute',
                choices: _attributes(state),
                selected: state.selectedAttribute,
                onSelected: cubit.setAttributeFilter,
              ),
            if (state.availableTraits.isNotEmpty)
              _FilterMenu(
                name: 'trait',
                label: 'Trait',
                noneLabel: 'Any trait',
                choices: _traits(state),
                selected: _chosenTrait(state),
                onSelected: cubit.setTraitFilter,
              ),
            if (state.hasActiveFilters) const _ClearFilters(),
          ],
        ),
      ],
    );
  }
}

Widget _chip<T>(
  _Choice<T> choice,
  T? selected,
  ValueChanged<T?> onSelected, {
  Widget? icon,
}) {
  final (value, id, label) = choice;
  return Semantics(
    identifier: 'corsair_catalog_$id',
    child: RealmChip(
      key: ValueKey('corsair_catalog_$id'),
      icon: icon,
      selected: selected == value,
      onSelected: (isOn) => onSelected(isOn ? value : null),
      child: Text(label),
    ),
  );
}

/// A round button in a color of the cards.
class const _ColorGem({
  required final CardColor color,
  required final bool isSelected,
  required final ValueChanged<bool> onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final label = cardColorLabel(color);
    return Semantics(
      identifier: 'corsair_catalog_color_${color.name}',
      child: RealmPressable.builder(
        key: ValueKey('corsair_catalog_color_${color.name}'),
        onPressed: () => onSelected(!isSelected),
        selected: isSelected,
        builder: (context, states) => RealmTooltip(
          message: label,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Container(
                width: 36,
                height: 36,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: .circle,
                  border: Border.all(
                    width: 2,
                    color: isSelected
                        ? colors.ink
                        : states.contains(WidgetState.hovered) ||
                              states.contains(WidgetState.focused)
                        ? colors.lineStrong
                        : colors.ink.withValues(alpha: 0),
                  ),
                ),
                child: _ColorDot(
                  color: color,
                  child: isSelected
                      ? Icon(
                          RealmIcons.check,
                          size: 16,
                          color: cardColorOnAccent(color),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class const _ColorDot({required final CardColor color, final Widget? child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: cardColorAccent(color, .light),
      shape: .circle,
      // Or a black one is lost at night.
      border: Border.all(color: context.colors.lineStrong),
    ),
    child: child,
  );
}

/// A chip that opens the [choices] of a filter, and shows the chosen one.
class const _FilterMenu<T extends Object>({
  required final String name,
  required final String label,
  required final String noneLabel,
  required final List<_Choice<T>> choices,
  required final T? selected,
  // ignore: unsafe_variance, as in every control that has a choice
  required final ValueChanged<T?> onSelected,

  /// What the chip says about a choice, if that is not its name.
  final String Function(String label)? chosenLabel,
}) extends StatelessWidget {
  Future<void> _open(BuildContext context) async {
    final choice = await showRealmMenu<T?>(
      context: context,
      options: _options(name, noneLabel, choices),
      selected: selected,
    );
    if (choice != null) {
      onSelected(choice.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chosen = choices
        .where((choice) => choice.$1 == selected)
        .firstOrNull
        ?.$3;
    return Semantics(
      identifier: 'corsair_catalog_filter_$name',
      child: Builder(
        builder: (context) => RealmChip(
          key: ValueKey('corsair_catalog_filter_$name'),
          selected: chosen != null,
          onSelected: (_) => _open(context).ignore(),
          child: Row(
            mainAxisSize: .min,
            spacing: 4,
            children: [
              Flexible(
                child: Text(
                  chosen == null ? label : chosenLabel?.call(chosen) ?? chosen,
                  semanticsLabel: chosen == null ? null : '$label: $chosen',
                ),
              ),
              const Icon(RealmIcons.chevronDown, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// All filters below each other, for a sheet.
class const _FilterGroups({required final CatalogReady state})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CatalogCubit>();
    final words = state.catalog.words;
    Widget group(String title, List<Widget> chips) => Column(
      crossAxisAlignment: .start,
      children: [
        Text(title, style: context.texts.label),
        Wrap(spacing: 8, children: chips),
      ],
    );
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        if (state.availablePackIds.length > 1)
          group('Pack', [
            for (final pack in _packs(state))
              _chip(pack, state.selectedPackId, cubit.setPackFilter),
          ]),
        group('Color', [
          for (final color in CardColor.values)
            _chip(
              (color, 'color_${color.name}', cardColorLabel(color)),
              state.selectedColor,
              cubit.setColorFilter,
              icon: SizedBox.square(
                dimension: 14,
                child: _ColorDot(color: color),
              ),
            ),
        ]),
        group('Type', [
          for (final type in CardType.values)
            _chip(
              (type, 'type_${type.name}', words.cardType(type)),
              state.selectedType,
              cubit.setTypeFilter,
            ),
        ]),
        if (state.availableCosts.isNotEmpty)
          group('Cost', [
            for (final cost in _costs(state))
              _chip(cost, state.selectedCost, cubit.setCostFilter),
          ]),
        if (state.availableKeywords.isNotEmpty)
          group('Keyword', [
            for (final keyword in _keywords(state))
              _chip(keyword, state.selectedKeyword, cubit.setKeywordFilter),
          ]),
        if (state.availableAttributes.isNotEmpty)
          group('Attribute', [
            for (final attribute in _attributes(state))
              _chip(
                attribute,
                state.selectedAttribute,
                cubit.setAttributeFilter,
                icon: AttributeSign(attribute.$1, size: 18),
              ),
          ]),
        if (state.availableTraits.isNotEmpty)
          // There can be hundreds of them.
          Semantics(
            identifier: 'corsair_catalog_filter_trait',
            child: RealmSelect<String?>(
              key: const ValueKey('corsair_catalog_filter_trait'),
              label: 'Trait',
              value: _chosenTrait(state),
              options: _options('trait', 'Any trait', _traits(state)),
              onChanged: cubit.setTraitFilter,
            ),
          ),
      ],
    );
  }
}
