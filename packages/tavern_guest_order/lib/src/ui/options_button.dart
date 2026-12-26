import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/cart_cubit.dart';
import '../cubit/table_cubit.dart';
import 'order_strings.dart';

/// Lets a guest pick options for [item], and puts it in the cart like that.
/// Takes no space until the guest can order. Needs a [CartCubit] and a
/// [TableCubit] above the app's navigator.
class OptionsButton extends StatelessWidget {
  /// Creates the button in the language [languageCode].
  const OptionsButton({
    required this.item,
    required this.groups,
    required this.languageCode,
    super.key,
  });

  /// The item to order.
  final MenuItemDto item;

  /// What there is to choose, in this order.
  final List<OptionGroupDto> groups;

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    if (!context.watch<TableCubit>().canOrder) {
      return const SizedBox.shrink();
    }
    final strings = OrderStrings.fromCode(languageCode);
    final id = 'tavern_order_choose_${item.id}';
    return BlocBuilder<CartCubit, CartState>(
      builder: (context, state) {
        final pieces = state.cart.piecesOf(item);
        final label = pieces == 0
            ? strings.choose
            : '${strings.choose} ($pieces)';
        return Semantics(
          identifier: id,
          child: RealmButton.soft(
            key: ValueKey(id),
            onPressed: state.canChange
                ? () => showRealmSheet<void>(
                    context: context,
                    label: item.name.resolve(languageCode),
                    scrolls: false,
                    builder: (_) => _OptionsSheet(
                      item: item,
                      groups: groups,
                      languageCode: languageCode,
                    ),
                  )
                : null,
            icon: const Icon(RealmIcons.sliders),
            child: Text(
              label,
              semanticsLabel: '$label: ${item.name.resolve(languageCode)}',
            ),
          ),
        );
      },
    );
  }
}

class _OptionsSheet extends StatefulWidget {
  const _OptionsSheet({
    required this.item,
    required this.groups,
    required this.languageCode,
  });

  final MenuItemDto item;
  final List<OptionGroupDto> groups;
  final String languageCode;

  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  final Set<String> _picked = {};

  late final OrderStrings _strings = .fromCode(widget.languageCode);

  /// How many options of [group] are picked.
  int _count(OptionGroupDto group) =>
      group.options.where((option) => _picked.contains(option.id)).length;

  void _toggle(OptionGroupDto group, MenuOptionDto option) => setState(() {
    if (_picked.remove(option.id)) {
      return;
    }
    if (group.max == 1) {
      // Another one takes its place.
      _picked.removeAll(group.options.map((option) => option.id));
    }
    _picked.add(option.id);
  });

  void _add(CartItem entry) {
    final cart = context.read<CartCubit>();
    cart.setQuantity(entry, cart.state.cart.quantityOf(entry.id) + 1);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:texts) = RealmStyle.of(context);
    final item = widget.item;
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        // Only the button stays in sight: a long name in large text would leave
        // no room for the options.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
          child: Align(
            alignment: .centerEnd,
            child: Semantics(
              identifier: 'tavern_order_options_close_button',
              child: RealmIconButton(
                key: const ValueKey('tavern_order_options_close_button'),
                icon: const Icon(RealmIcons.close),
                tooltip: RealmLabels.of(context).close,
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Semantics(
                    header: true,
                    child: Text(
                      item.name.resolve(widget.languageCode),
                      style: texts.heading,
                    ),
                  ),
                ),
                for (final group in widget.groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Semantics(
                      header: true,
                      child: Text(
                        group.name.resolve(widget.languageCode),
                        style: texts.name,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(_strings.howMany(group), style: texts.small),
                  ),
                  for (final option in group.options) _option(group, option),
                ],
              ],
            ),
          ),
        ),
        const RealmDivider(space: 1),
        SafeArea(
          top: false,
          child: Padding(padding: const EdgeInsets.all(16), child: _button()),
        ),
      ],
    );
  }

  Widget _option(OptionGroupDto group, MenuOptionDto option) {
    final isPicked = _picked.contains(option.id);
    final canPick =
        option.isAvailable &&
        (isPicked || group.max == 1 || _count(group) < group.max);
    final id = 'tavern_order_option_${option.id}';
    final allergens = [
      for (final allergen in Allergen.values)
        if (option.allergens.contains(allergen))
          allergen.label.resolve(widget.languageCode),
    ].join(', ');
    final details = [
      if (!option.isAvailable)
        _strings.soldOut
      else if (option.price.minorUnits > 0)
        '+ ${_strings.price(option.price)}',
      if (allergens.isNotEmpty) '${_strings.contains}: $allergens',
    ];
    return Semantics(
      identifier: id,
      child: RealmCheckTile(
        key: ValueKey(id),
        value: isPicked,
        isOneOfMany: group.max == 1,
        onChanged: canPick ? (_) => _toggle(group, option) : null,
        title: Text(option.name.resolve(widget.languageCode)),
        subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      ),
    );
  }

  Widget _button() => BlocBuilder<CartCubit, CartState>(
    builder: (context, state) {
      final options = pickOptions(widget.groups, _picked);
      final entry = CartItem(widget.item, options ?? const []);
      final inCart = state.cart.quantityOf(entry.id);
      final hasRoom = inCart == 0
          ? state.cart.quantities.length < maxOrderLines
          : inCart < maxOrderQuantity;
      return Semantics(
        identifier: 'tavern_order_options_add_button',
        child: RealmButton(
          key: const ValueKey('tavern_order_options_add_button'),
          onPressed: options != null && hasRoom && state.canChange
              ? () => _add(entry)
              : null,
          child: Text(
            options == null
                ? _strings.pickFirst
                : '${_strings.add}  ${_strings.price(entry.price)}',
          ),
        ),
      );
    },
  );
}
