import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/menu_cubit.dart';
import 'menu_strings.dart';

/// The guest menu. Needs a [MenuCubit] above it.
class MenuScreen extends StatefulWidget {
  /// Creates the menu screen in [language].
  const MenuScreen({
    required this.language,
    super.key,
    this.itemAction,
    this.canTake,
  });

  /// How often it fetches the menu again while it is open.
  static const refreshEvery = Duration(minutes: 2);

  /// Language for the screen and the venue's own texts.
  final MenuLanguage language;

  /// Builds what a guest can do with an item that is not sold out, if anything.
  final Widget Function(MenuDto menu, MenuItemDto item)? itemAction;

  /// Whether a newer menu can replace this one without a word, or `null` for
  /// always. Asked every [refreshEvery].
  final bool Function(BuildContext context, MenuDto menu)? canTake;

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  late final Timer _refreshing;

  @override
  void initState() {
    super.initState();
    _refreshing = Timer.periodic(
      MenuScreen.refreshEvery,
      (_) => unawaited(
        context.read<MenuCubit>().refresh(
          canTake: (menu) =>
              mounted && (widget.canTake?.call(context, menu) ?? true),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _refreshing.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<MenuCubit, MenuState>(
    builder: (context, state) => switch (state) {
      MenuLoading() => Center(
        child: RealmSpinner(semanticsLabel: widget.language.loading),
      ),
      MenuFailure() => _Message(
        text: widget.language.failed,
        action: Semantics(
          identifier: 'tavern_menu_retry_button',
          child: RealmButton(
            key: const ValueKey('tavern_menu_retry_button'),
            onPressed: context.read<MenuCubit>().load,
            child: Text(widget.language.retry),
          ),
        ),
      ),
      MenuReady(:final menu)
          when menu.categories.every((category) => category.items.isEmpty) =>
        _Message(text: widget.language.empty),
      MenuReady() => _MenuList(
        state: state,
        language: widget.language,
        itemAction: widget.itemAction,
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
          Text(text, textAlign: .center, style: context.texts.name),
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
              child: Text(language.askStaff, style: context.texts.small),
            ),
            if (categories.isEmpty) _Message(text: language.allHidden),
            for (final category in categories) ...[
              Padding(
                padding: const EdgeInsets.only(top: 24, bottom: 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    category.name.resolve(language.name),
                    style: context.texts.heading,
                  ),
                ),
              ),
              if (category.hours.isNotEmpty)
                Text(
                  language.served(category),
                  key: ValueKey('tavern_menu_hours_${category.id}'),
                  style: context.texts.body.copyWith(
                    color: context.colors.inkSoft,
                  ),
                ),
              for (final item in category.items) ...[
                _MenuItemTile(
                  key: ValueKey('tavern_menu_item_${item.id}'),
                  item: item,
                  groups: state.menu.groupsOf(item),
                  isAvailable: state.menu.canOrder(item, atAnyTime: true),
                  isServedNow: category.isServedNow,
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
    final texts = context.texts;
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(language.avoid, style: texts.name),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final allergen in state.menuAllergens)
              Semantics(
                identifier: 'tavern_menu_avoid_${allergen.name}',
                child: RealmChip(
                  key: ValueKey('tavern_menu_avoid_${allergen.name}'),
                  selected: state.avoided.contains(allergen),
                  onSelected: (_) =>
                      context.read<MenuCubit>().toggleAvoided(allergen),
                  child: Text(allergen.label.resolve(language.name)),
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
    required this.isServedNow,
    required this.language,
    super.key,
  });

  final MenuItemDto item;

  /// What guests can choose about it.
  final List<OptionGroupDto> groups;
  final bool isAvailable;
  final bool isServedNow;
  final MenuLanguage language;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    final muted = colors.inkSoft;
    final titleStyle = texts.name.copyWith(
      color: isAvailable && isServedNow ? null : muted,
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
                Column(
                  crossAxisAlignment: .end,
                  children: [
                    Text(
                      isAvailable
                          ? language.price(item.currentPrice)
                          : language.soldOut,
                      style: titleStyle,
                    ),
                    if (item.priceNow != null && isAvailable)
                      Text(
                        language.price(item.price),
                        semanticsLabel: language.insteadOf(item.price),
                        style: texts.small.copyWith(
                          color: muted,
                          decoration: .lineThrough,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (item.description case final description?)
              Text(
                description.resolve(language.name),
                style: texts.body.copyWith(color: muted),
              ),
            if (allergens.isNotEmpty)
              Text(
                '${language.contains}: $allergens',
                style: texts.small.copyWith(color: muted),
              ),
            for (final group in groups)
              if (group.options.any((option) => option.isAvailable))
                Text(
                  '${group.name.resolve(language.name)}: '
                  '${group.options.where((o) => o.isAvailable).map(_option).join(', ')}',
                  style: texts.small.copyWith(color: muted),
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
