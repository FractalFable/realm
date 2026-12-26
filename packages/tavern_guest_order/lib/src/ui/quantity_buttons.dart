import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/cart_cubit.dart';
import '../cubit/table_cubit.dart';
import 'order_strings.dart';

/// Puts [item] in the cart, and changes how many of it the guest wants. Nothing
/// can be added until the guest's table is found, or a guest without one can
/// order to take away. Needs a [CartCubit] and a
/// [TableCubit] above it.
class QuantityButtons extends StatefulWidget {
  /// Creates the buttons in the language [languageCode].
  const QuantityButtons({
    required this.item,
    required this.languageCode,
    super.key,
  });

  /// The item to order.
  final CartItem item;

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  State<QuantityButtons> createState() => _QuantityButtonsState();
}

class _QuantityButtonsState extends State<QuantityButtons> {
  /// Of the button that adds one, before and after the first. Without it, people
  /// who use a keyboard would start again at the top of the page.
  final _add = FocusNode();
  final _less = FocusNode();

  @override
  void dispose() {
    _add.dispose();
    _less.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final QuantityButtons(:item, :languageCode) = widget;
    final canOrder = context.watch<TableCubit>().canOrder;
    final strings = OrderStrings.fromCode(languageCode);
    final name = item.item.name.resolve(languageCode);
    final cubit = context.read<CartCubit>();
    return BlocBuilder<CartCubit, CartState>(
      builder: (context, state) {
        final quantity = state.cart.quantityOf(item.id);
        void Function()? change(int by) =>
            state.canChange &&
                (canOrder || by < 0) &&
                quantity + by <= maxOrderQuantity
            ? () {
                if (quantity + by == 0 && _less.hasFocus) {
                  _add.requestFocus();
                }
                cubit.setQuantity(item, quantity + by);
              }
            : null;
        if (quantity == 0) {
          if (!canOrder) {
            return const SizedBox.shrink();
          }
          return Semantics(
            identifier: 'tavern_order_add_${item.id}',
            child: RealmButton.soft(
              key: ValueKey('tavern_order_add_${item.id}'),
              focusNode: _add,
              onPressed: state.cart.quantities.length < maxOrderLines
                  ? change(1)
                  : null,
              icon: const Icon(RealmIcons.add),
              child: Text(strings.add, semanticsLabel: '${strings.add}: $name'),
            ),
          );
        }
        return Row(
          mainAxisSize: .min,
          children: [
            Semantics(
              identifier: 'tavern_order_less_${item.id}',
              child: RealmIconButton(
                key: ValueKey('tavern_order_less_${item.id}'),
                focusNode: _less,
                tooltip: strings.less(name),
                onPressed: change(-1),
                icon: const Icon(RealmIcons.remove),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '$quantity',
                  textAlign: .center,
                  style: context.texts.name,
                ),
              ),
            ),
            Semantics(
              identifier: 'tavern_order_more_${item.id}',
              child: RealmIconButton(
                key: ValueKey('tavern_order_more_${item.id}'),
                focusNode: _add,
                tooltip: strings.more(name),
                onPressed: change(1),
                icon: const Icon(RealmIcons.add),
              ),
            ),
          ],
        );
      },
    );
  }
}
