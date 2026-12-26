import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/table_cubit.dart';
import 'order_strings.dart';

/// Names the guest's table, or says how to order without one, or why they
/// cannot order. Needs a [TableCubit] above it.
class TableNotice extends StatelessWidget {
  /// Creates the notice in the language [languageCode].
  const TableNotice({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final strings = OrderStrings.fromCode(languageCode);
    return BlocBuilder<TableCubit, TableState>(
      builder: (context, state) {
        final text = switch (state) {
          TableLoading() => null,
          TableFound(:final table) => strings.table(table),
          TableTakeaway(takeaway: TakeawayDto(isVenueOpen: false)) =>
            strings.takeawayClosed,
          TableTakeaway(takeaway: TakeawayDto(isPaused: true)) =>
            strings.takeawayOff,
          TableTakeaway() => strings.takeaway,
          TableUnknown() => strings.unknownTable,
          TableFailure() => strings.tableFailed,
        };
        if (text == null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              Text(
                text,
                key: const ValueKey('tavern_order_table_notice'),
                textAlign: .center,
              ),
              if (state is TableFailure)
                Semantics(
                  identifier: 'tavern_order_table_retry_button',
                  child: RealmButton.quiet(
                    key: const ValueKey('tavern_order_table_retry_button'),
                    onPressed: context.read<TableCubit>().load,
                    child: Text(strings.retry),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
