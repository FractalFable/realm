import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/menu_cubit.dart';
import 'menu_strings.dart';

/// The guest menu. Needs a [MenuCubit] above it.
class MenuScreen extends StatelessWidget {
  /// Creates the menu screen in [language].
  const MenuScreen({required this.language, super.key, this.itemAction});

  /// Language for the screen and the venue's own texts.
  final MenuLanguage language;

  /// Builds what a guest can do with an item that is not sold out, if anything.
  final Widget Function(MenuDto menu, MenuItemDto item)? itemAction;

  @override
  Widget build(BuildContext context) => BlocBuilder<MenuCubit, MenuState>(
    builder: (context, state) => switch (state) {
      MenuLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: language.loading),
      ),
      MenuFailure() => _Message(
        text: language.failed,
        action: Semantics(
          identifier: 'tavern_menu_retry_button',
          child: FilledButton(
            key: const ValueKey('tavern_menu_retry_button'),
            onPressed: context.read<MenuCubit>().load,
            child: Text(language.retry),
          ),
        ),
      ),
      MenuReady(:final menu)
          when menu.categories.every((category) => category.items.isEmpty) =>
        _Message(text: language.empty),
      MenuReady() => _MenuList(
        state: state,
        language: language,
        itemAction: itemAction,
      ),
    },
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: .min,
        spacing: 16,
        children: [
          Text(
            text,
            textAlign: .center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          ?action,
        ],
      ),
    ),
  );
}

class _MenuList extends StatelessWidget {
  const _MenuList({
    required this.state,
    required this.language,
    required this.itemAction,
  });

  final MenuReady state;
  final MenuLanguage language;
  final Widget Function(MenuDto menu, MenuItemDto item)? itemAction;

  @override
  Widget build(BuildContext context) {
    final categories = state.visibleCategories;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          key: const ValueKey('tavern_menu_list'),
          primary: true, // Scrolls together with what an app has above it.
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (state.menuAllergens.isNotEmpty)
              _AllergenFilter(state: state, language: language),
            // Also without a filter: the venue may not have entered allergens.
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                language.askStaff,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (categories.isEmpty) _Message(text: language.allHidden),
            for (final category in categories) ...[
              Padding(
                padding: const EdgeInsets.only(top: 24, bottom: 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    category.name.resolve(language.name),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
              for (final item in category.items) ...[
                _MenuItemTile(
                  key: ValueKey('tavern_menu_item_${item.id}'),
                  item: item,
                  groups: state.menu.groupsOf(item),
                  isAvailable: state.menu.canOrder(item),
                  language: language,
                ),
                if (itemAction case final build? when state.menu.canOrder(item))
                  Align(
                    alignment: .centerRight,
                    child: build(state.menu, item),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _AllergenFilter extends StatelessWidget {
  const _AllergenFilter({required this.state, required this.language});

  final MenuReady state;
  final MenuLanguage language;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(language.avoid, style: textTheme.titleSmall),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final allergen in state.menuAllergens)
              Semantics(
                identifier: 'tavern_menu_avoid_${allergen.name}',
                child: FilterChip(
                  key: ValueKey('tavern_menu_avoid_${allergen.name}'),
                  label: Text(allergen.label.resolve(language.name)),
                  selected: state.avoided.contains(allergen),
                  onSelected: (_) =>
                      context.read<MenuCubit>().toggleAvoided(allergen),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MenuItemTile extends StatelessWidget {
  const _MenuItemTile({
    required this.item,
    required this.groups,
    required this.isAvailable,
    required this.language,
    super.key,
  });

  final MenuItemDto item;

  /// What guests can choose about it.
  final List<OptionGroupDto> groups;
  final bool isAvailable;
  final MenuLanguage language;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final muted = colorScheme.onSurfaceVariant;
    final titleStyle = textTheme.titleMedium?.copyWith(
      color: isAvailable ? null : muted,
    );
    final allergens = _names(item.allergens);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 2,
          children: [
            Row(
              crossAxisAlignment: .start,
              spacing: 16,
              children: [
                Expanded(
                  child: Text(
                    item.name.resolve(language.name),
                    style: titleStyle,
                  ),
                ),
                Text(
                  isAvailable ? language.price(item.price) : language.soldOut,
                  style: titleStyle,
                ),
              ],
            ),
            if (item.description case final description?)
              Text(
                description.resolve(language.name),
                style: textTheme.bodyMedium?.copyWith(color: muted),
              ),
            if (allergens.isNotEmpty)
              Text(
                '${language.contains}: $allergens',
                style: textTheme.bodySmall?.copyWith(color: muted),
              ),
            for (final group in groups)
              if (group.options.any((option) => option.isAvailable))
                Text(
                  '${group.name.resolve(language.name)}: '
                  '${group.options.where((o) => o.isAvailable).map(_option).join(', ')}',
                  style: textTheme.bodySmall?.copyWith(color: muted),
                ),
          ],
        ),
      ),
    );
  }

  /// Such as `Oat milk +€0.40 (Gluten)`.
  String _option(MenuOptionDto option) => [
    option.name.resolve(language.name),
    if (option.price.minorUnits > 0) '+${language.price(option.price)}',
    if (_names(option.allergens) case final names when names.isNotEmpty)
      '($names)',
  ].join(' ');

  String _names(Set<Allergen> allergens) => [
    for (final allergen in Allergen.values)
      if (allergens.contains(allergen)) allergen.label.resolve(language.name),
  ].join(', ');
}
