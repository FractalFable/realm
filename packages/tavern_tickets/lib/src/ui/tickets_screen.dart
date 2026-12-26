import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/tickets_cubit.dart';
import 'ticket_card.dart';
import 'tickets_strings.dart';

/// What one station has to make, the longest wait first. Needs a
/// [TicketsCubit] above it.
class TicketsScreen extends StatefulWidget {
  /// Creates the display.
  const TicketsScreen({
    required this.isSoundOn,
    required this.onSoundChanged,
    required this.onOpenRecipe,
    super.key,
    this.lateAfter = const Duration(minutes: 15),
    this.clock = DateTime.now,
  });

  /// Whether a new ticket rings.
  final bool isSoundOn;

  /// Called when somebody turns the sound on or off.
  final ValueChanged<bool> onSoundChanged;

  /// Called when somebody wants to read how to make a line of a ticket.
  final ValueChanged<TicketLineDto> onOpenRecipe;

  /// After how long a ticket stands out.
  final Duration lateAfter;

  /// Tells the time.
  final DateTime Function() clock;

  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> {
  static const _spacing = 12.0;
  static const _minCardWidth = 300.0;

  late final Timer _everyHalfMinute;

  @override
  void initState() {
    super.initState();
    // The cards say how long the guest has waited.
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
    final strings = TicketsStrings.of(context);
    final station = context.read<TicketsCubit>().station;
    return BlocBuilder<TicketsCubit, TicketBoard>(
      builder: (context, board) => Column(
        crossAxisAlignment: .stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    [
                      strings.station(station),
                      if (board.tickets case final tickets?)
                        '(${tickets.length})',
                    ].join(' '),
                    style: context.texts.heading,
                  ),
                ),
              ),
              Semantics(
                identifier: 'tavern_tickets_sound_button',
                child: RealmIconButton(
                  key: const ValueKey('tavern_tickets_sound_button'),
                  tooltip: widget.isSoundOn
                      ? strings.soundOn
                      : strings.soundOff,
                  onPressed: () => widget.onSoundChanged(!widget.isSoundOn),
                  icon: Icon(
                    widget.isSoundOn
                        ? RealmIcons.bellRinging
                        : RealmIcons.bellSlash,
                  ),
                ),
              ),
            ],
          ),
          if (board.tickets != null && (board.error != null || !board.isLive))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  board.error == null ? strings.offline : strings.outdated,
                  key: const ValueKey('tavern_tickets_connection'),
                  style: TextStyle(color: context.colors.danger),
                ),
              ),
            ),
          Expanded(child: _body(board, strings)),
        ],
      ),
    );
  }

  Widget _body(TicketBoard board, TicketsStrings strings) =>
      switch (board.tickets) {
        null when board.error != null => Center(
          child: Column(
            mainAxisSize: .min,
            spacing: 16,
            children: [
              Text(strings.explain(board.error!), textAlign: .center),
              Semantics(
                identifier: 'tavern_tickets_retry_button',
                child: RealmButton(
                  key: const ValueKey('tavern_tickets_retry_button'),
                  onPressed: context.read<TicketsCubit>().refresh,
                  child: Text(strings.retry),
                ),
              ),
            ],
          ),
        ),
        null => Center(child: RealmSpinner(semanticsLabel: strings.loading)),
        [] => Center(
          child: SingleChildScrollView(
            child: Column(
              spacing: 16,
              children: [
                const SleepingDragon(),
                Text(strings.empty, textAlign: .center),
              ],
            ),
          ),
        ),
        final tickets => LayoutBuilder(
          builder: (context, constraints) {
            final columns = max(
              1,
              (constraints.maxWidth + _spacing) ~/ (_minCardWidth + _spacing),
            );
            final width =
                (constraints.maxWidth - (columns - 1) * _spacing) / columns;
            return SingleChildScrollView(
              // Row by row, so the longest waits are at the top.
              child: Wrap(
                spacing: _spacing,
                runSpacing: _spacing,
                children: [
                  for (final ticket in tickets)
                    SizedBox(
                      key: ValueKey('tavern_tickets_order_${ticket.orderId}'),
                      // Rounding must not push the last card to the next row.
                      width: width.floorToDouble(),
                      child: _card(ticket, board, strings),
                    ),
                ],
              ),
            );
          },
        ),
      };

  Widget _card(TicketDto ticket, TicketBoard board, TicketsStrings strings) {
    final wait = widget.clock().difference(ticket.placedAt);
    return TicketCard(
      ticket: ticket,
      wait: wait,
      isLate: wait >= widget.lateAfter,
      strings: strings,
      onOpenRecipe: widget.onOpenRecipe,
      onDone: board.finishing.contains(ticket.orderId)
          ? null
          : () => unawaited(_finish(ticket, strings)),
    );
  }

  Future<void> _finish(TicketDto ticket, TicketsStrings strings) async {
    final toasts = RealmToasts.of(context);
    final error = await context.read<TicketsCubit>().finish(ticket);
    if (error != null) {
      toasts.show('${strings.order(ticket.number)}: ${strings.explain(error)}');
    }
  }
}
