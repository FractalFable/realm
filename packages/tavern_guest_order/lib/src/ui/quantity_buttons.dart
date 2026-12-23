import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/cart_cubit.dart';
import '../cubit/table_cubit.dart';
import 'order_strings.dart';

/// Puts [item] in the cart, and changes how many of it the guest wants. Nothing
/// can be added until the guest's table is found. Needs a [CartCubit] and a
/// [TableCubit] above it.
class QuantityButtons extends StatelessWidget {
  /// Creates the buttons in the language [languageCode].
  const QuantityButtons({
    required this.item,
    required this.languageCode,
    super.key,
  });

  /// The item to order.
  final MenuItemDto item;

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final canOrder = context.watch<TableCubit>().code != null;
    final strings = OrderStrings.fromCode(languageCode);
    final name = item.name.resolve(languageCode);
    final cubit = context.read<CartCubit>();
    return BlocBuilder<CartCubit, CartState>(
      builder: (context, state) {
        final quantity = state.cart.quantityOf(item.id);
        void Function()? change(int by) =>
            state.canChange &&
                (canOrder || by < 0) &&
                quantity + by <= maxOrderQuantity
            ? () => cubit.setQuantity(item, quantity + by)
            : null;
        if (quantity == 0) {
          if (!canOrder) {
            return const SizedBox.shrink();
          }
          return Semantics(
            identifier: 'tavern_order_add_${item.id}',
            child: FilledButton.tonalIcon(
              key: ValueKey('tavern_order_add_${item.id}'),
              onPressed: state.cart.quantities.length < maxOrderLines
                  ? change(1)
                  : null,
              icon: const Icon(Icons.add),
              label: Text(strings.add, semanticsLabel: '${strings.add}: $name'),
            ),
          );
        }
        return Row(
          mainAxisSize: .min,
          children: [
            Semantics(
              identifier: 'tavern_order_less_${item.id}',
              child: IconButton(
                key: ValueKey('tavern_order_less_${item.id}'),
                tooltip: strings.less(name),
                onPressed: change(-1),
                icon: const Icon(Icons.remove),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '$quantity',
                  textAlign: .center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            Semantics(
              identifier: 'tavern_order_more_${item.id}',
              child: IconButton(
                key: ValueKey('tavern_order_more_${item.id}'),
                tooltip: strings.more(name),
                onPressed: change(1),
                icon: const Icon(Icons.add),
              ),
            ),
          ],
        );
      },
    );
  }
}
