import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/order_board_cubit.dart';
import 'board_strings.dart';
import 'order_card.dart';
import 'table_call_strip.dart';

/// Guests who call, and every open order by what has to happen next. Needs an
/// [OrderBoardCubit] above it.
class OrderBoardScreen extends StatefulWidget {
  /// Creates the board.
  const OrderBoardScreen({
    required this.isSoundOn,
    required this.onSoundChanged,
    super.key,
    this.header,
    this.clock = DateTime.now,
  });

  /// What else staff need here, above the orders. On a small screen it scrolls
  /// away with them.
  final Widget? header;

  /// Whether a new order or call rings.
  final bool isSoundOn;

  /// Called when the waiter turns the sound on or off.
  final ValueChanged<bool> onSoundChanged;

  /// Tells the time.
  final DateTime Function() clock;

  @override
  State<OrderBoardScreen> createState() => _OrderBoardScreenState();
}

class _OrderBoardScreenState extends State<OrderBoardScreen> {
  static const _columns = <OrderStatus>[.placed, .accepted, .ready];

  late final Timer _everyHalfMinute;

  @override
  void initState() {
    super.initState();
    // The cards say how long ago an order came in.
    _everyHalfMinute = Timer.periodic(
      const Duration(seconds: 30),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _everyHalfMinute.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = BoardStrings.of(context);
    return BlocBuilder<OrderBoardCubit, OrderBoard>(
      builder: (context, board) => LayoutBuilder(
        builder: (context, constraints) {
          final BoxConstraints(:maxWidth, :maxHeight) = constraints;
          // Also a phone on its side, which has no room for a second list, and
          // a tablet with large text, which would push the orders out of sight.
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final isSmall = maxWidth < 840 * scale || maxHeight < 480 * scale;
          return isSmall
              ? ListView(
                  key: const ValueKey('tavern_board_list'),
                  children: [
                    ..._top(board, strings, isInList: true),
                    ..._list(board, strings),
                  ],
                )
              : Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    ..._top(board, strings, isInList: false),
                    Expanded(child: _columnsOf(board, strings)),
                  ],
                );
        },
      ),
    );
  }

  /// Everything above the orders.
  List<Widget> _top(
    OrderBoard board,
    BoardStrings strings, {
    required bool isInList,
  }) => [
    ?widget.header,
    Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              strings.title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
        ),
        Semantics(
          identifier: 'tavern_board_sound_button',
          child: IconButton(
            key: const ValueKey('tavern_board_sound_button'),
            tooltip: widget.isSoundOn ? strings.soundOn : strings.soundOff,
            onPressed: () => widget.onSoundChanged(!widget.isSoundOn),
            icon: Icon(
              widget.isSoundOn
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
            ),
          ),
        ),
      ],
    ),
    if (board.orders != null && (board.error != null || !board.isLive))
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Semantics(
          liveRegion: true,
          child: Text(
            board.error == null ? strings.offline : strings.outdated,
            key: const ValueKey('tavern_board_connection'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ),
    TableCallStrip(
      calls: board.calls ?? const [],
      now: widget.clock(),
      finishing: board.moving,
      strings: strings,
      onDone: (call) => unawaited(_finish(call, strings)),
      isInList: isInList,
    ),
  ];

  /// What there is instead of orders, or `null` if there are some.
  Widget? _message(OrderBoard board, BoardStrings strings) =>
      switch (board.orders) {
        null when board.error != null => Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(strings.explain(board.error!), textAlign: .center),
            Semantics(
              identifier: 'tavern_board_retry_button',
              child: FilledButton(
                key: const ValueKey('tavern_board_retry_button'),
                onPressed: context.read<OrderBoardCubit>().refresh,
                child: Text(strings.retry),
              ),
            ),
          ],
        ),
        null => CircularProgressIndicator(semanticsLabel: strings.loading),
        [] => Text(strings.empty, textAlign: .center),
        _ => null,
      };

  /// The groups below each other, without the empty ones.
  List<Widget> _list(OrderBoard board, BoardStrings strings) => [
    if (_message(board, strings) case final message?)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Center(child: message),
      )
    else
      for (final status in _columns)
        if (board.orders!.any((order) => order.status == status))
          ..._group(status, board.orders!, board, strings),
  ];

  /// The groups next to each other.
  Widget _columnsOf(OrderBoard board, BoardStrings strings) =>
      switch (_message(board, strings)) {
        final message? => Center(child: message),
        null => Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            for (final status in _columns)
              Expanded(
                child: ListView(
                  key: ValueKey('tavern_board_${status.name}'),
                  children: _group(status, board.orders!, board, strings),
                ),
              ),
          ],
        ),
      };

  List<Widget> _group(
    OrderStatus status,
    List<OrderDto> orders,
    OrderBoard board,
    BoardStrings strings,
  ) {
    final group = orders.where((order) => order.status == status).toList();
    final title = switch (status) {
      .placed => strings.placed,
      .accepted => strings.accepted,
      _ => strings.ready,
    };
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Semantics(
          header: true,
          child: Text(
            '$title (${group.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      for (final order in group)
        OrderCard(
          key: ValueKey('tavern_board_order_${order.id}'),
          order: order,
          age: widget.clock().difference(order.placedAt),
          isMoving: board.moving.contains(order.id),
          strings: strings,
          onMove: (status) => unawaited(_move(order, status, strings)),
        ),
    ];
  }

  Future<void> _move(
    OrderDto order,
    OrderStatus status,
    BoardStrings strings,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<OrderBoardCubit>().move(order, status);
    if (error != null) {
      _say(
        messenger,
        '${strings.order(order.number)}: ${strings.explain(error)}',
      );
    }
  }

  Future<void> _finish(TableCallDto call, BoardStrings strings) async {
    final messenger = ScaffoldMessenger.of(context);
    final error = await context.read<OrderBoardCubit>().finish(call);
    if (error != null) {
      _say(messenger, '${strings.table(call.table)}: ${strings.callFailed}');
    }
  }

  static void _say(ScaffoldMessengerState messenger, String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
