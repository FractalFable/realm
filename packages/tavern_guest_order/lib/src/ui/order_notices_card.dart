import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/order_notices_cubit.dart';
import 'order_notices_strings.dart';

/// Lets a guest who waits for a takeaway order put the phone away, or says why
/// that is not possible. Takes no space if there is nothing to offer. Needs an
/// [OrderNoticesCubit] above it.
class OrderNoticesCard extends StatelessWidget {
  /// Creates the card in the language [languageCode].
  const OrderNoticesCard({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final strings = OrderNoticesStrings.fromCode(languageCode);
    final cubit = context.read<OrderNoticesCubit>();
    return BlocBuilder<OrderNoticesCubit, OrderNotices>(
      builder: (context, state) => switch (state) {
        OrderNoticesHidden() => const SizedBox.shrink(),
        OrderNoticesUnsupported(:final support) => _card(
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              strings.unsupported(support),
              key: const ValueKey('tavern_order_notices_note'),
            ),
          ),
        ),
        _ => _card(
          Semantics(
            identifier: 'tavern_order_notices_switch',
            liveRegion: true,
            child: RealmSwitchTile(
              key: const ValueKey('tavern_order_notices_switch'),
              leading: const Icon(RealmIcons.bell),
              title: Text(strings.title),
              subtitle: Text(switch (state) {
                OrderNoticesOff(wasRefused: true) => strings.refused,
                OrderNoticesChanging() => strings.changing,
                OrderNoticesUnsure() => strings.unsure,
                OrderNoticesOn() => strings.on,
                _ => strings.use,
              }),
              value: switch (state) {
                OrderNoticesOn() || OrderNoticesUnsure() => true,
                OrderNoticesChanging(:final isTurningOn) => isTurningOn,
                _ => false,
              },
              onChanged: switch (state) {
                OrderNoticesOn() ||
                OrderNoticesUnsure() => (_) => cubit.turnOff(),
                // Straight from the tap, or the browser may not ask.
                OrderNoticesOff() => (_) => cubit.turnOn(),
                _ => null,
              },
            ),
          ),
        ),
      },
    );
  }

  static Widget _card(Widget child) =>
      RealmCard(margin: const EdgeInsets.only(bottom: 8), child: child);
}
