import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/staff_reservations_cubit.dart';
import 'answer_dialogs.dart';
import 'staff_reservations_strings.dart';

/// The tables that guests want: first those that wait for an answer, and then
/// all others by day. Needs a [StaffReservationsCubit] above it.
class StaffReservationsScreen extends StatelessWidget {
  /// Creates the screen.
  const StaffReservationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = StaffReservationsStrings.of(context);
    final cubit = context.watch<StaffReservationsCubit>();
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Semantics(
          header: true,
          child: Text(strings.title, style: context.texts.heading),
        ),
        Expanded(
          child: switch (cubit.state) {
            StaffReservationsLoading() => Center(
              child: RealmSpinner(semanticsLabel: strings.loading),
            ),
            StaffReservationsFailure(:final error) => Center(
              child: Column(
                mainAxisSize: .min,
                spacing: 16,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(strings.explain(error), textAlign: .center),
                  ),
                  control(
                    'retry_button',
                    (key) => RealmButton(
                      key: key,
                      onPressed: () => unawaited(cubit.retry()),
                      child: Text(strings.retry),
                    ),
                  ),
                ],
              ),
            ),
            final StaffReservationsReady ready => _list(
              context,
              ready,
              strings,
            ),
          },
        ),
      ],
    );
  }

  Widget _list(
    BuildContext context,
    StaffReservationsReady ready,
    StaffReservationsStrings strings,
  ) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final now = ready.list.now;
    // Those that nobody has answered in time are with the others of that day.
    bool isWaiting(ReservationDto one) =>
        one.status == .requested && one.at.isAfter(now);
    final days = <String, List<ReservationDto>>{};
    for (final one in ready.current) {
      if (!isWaiting(one)) {
        (days[strings.day(one.at, now: now)] ??= []).add(one);
      }
    }
    final waiting = ready.current.where(isWaiting).toList();
    Widget card(ReservationDto one, {required bool hasDay}) => _Card(
      key: ValueKey('tavern_reservations_admin_${one.id}'),
      reservation: one,
      known: ready,
      hasDay: hasDay,
      strings: strings,
    );
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Semantics(header: true, child: Text(text, style: texts.name)),
    );
    return Align(
      alignment: .topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          key: const ValueKey('tavern_reservations_admin_list'),
          children: [
            if (ready.isOutdated)
              Semantics(
                liveRegion: true,
                child: Text(
                  strings.outdated,
                  style: TextStyle(color: colors.danger),
                ),
              ),
            if (ready.current.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(strings.empty),
              ),
            if (waiting.isNotEmpty) heading(strings.toAnswer),
            for (final one in waiting) card(one, hasDay: true),
            for (final MapEntry(key: day, value: all) in days.entries) ...[
              heading(day),
              for (final one in all) card(one, hasDay: false),
            ],
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.reservation,
    required this.known,
    required this.hasDay,
    required this.strings,
    super.key,
  });

  final ReservationDto reservation;
  final StaffReservationsReady known;

  /// Whether it says on which day the guests come.
  final bool hasDay;
  final StaffReservationsStrings strings;

  /// Sends what [ask] answers, unless that is `null`. The list can drop this card
  /// while staff think about it, so nothing here needs its context after that.
  Future<void> _answer(
    BuildContext context,
    ReservationStatus status,
    Future<({String? tableId})?> Function() ask,
  ) async {
    final toasts = RealmToasts.of(context);
    final cubit = context.read<StaffReservationsCubit>();
    final answer = await ask();
    // They may have signed out while the dialog was open.
    if (answer == null || cubit.isClosed) {
      return;
    }
    final error = await cubit.answer(
      reservation,
      status,
      tableId: answer.tableId,
    );
    if (error != null) {
      toasts.show('${reservation.name}: ${strings.explain(error)}');
    }
  }

  Future<void> _accept(BuildContext context) => _answer(
    context,
    .accepted,
    () => chooseTable(
      context,
      reservation,
      known,
      context.read<StaffReservationsCubit>(),
    ),
  );

  Future<void> _decline(BuildContext context) => _answer(
    context,
    .declined,
    () async => await confirmDecline(context, reservation, now: known.list.now)
        ? (tableId: null)
        : null,
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final ReservationDto(:id, :at, :name, :note, :status, :tableId) =
        reservation;
    final isSending = known.sending.contains(id);
    Widget button(
      String action,
      String label,
      Future<void> Function() onPressed, {
      bool isMain = false,
    }) {
      final onTap = isSending ? null : () => unawaited(onPressed());
      final text = Text(label, semanticsLabel: '$label: $name');
      // Tests find a reservation by its guest.
      return Semantics(
        identifier: 'tavern_reservations_admin_${action}_$name',
        child: isMain
            ? RealmButton(
                key: ValueKey('tavern_reservations_admin_${action}_$id'),
                onPressed: onTap,
                child: text,
              )
            : RealmButton.quiet(
                key: ValueKey('tavern_reservations_admin_${action}_$id'),
                onPressed: onTap,
                child: text,
              ),
      );
    }

    final decline = button('decline', strings.decline, () => _decline(context));
    final table = known.list.tables
        .where((table) => table.id == tableId)
        .firstOrNull;
    // A table that is gone counts as none.
    Future<({String? tableId})?> keepTable() async => (tableId: table?.id);
    return RealmCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 4,
          children: [
            Text(
              [
                if (hasDay) strings.day(at, now: known.list.now),
                strings.time(at),
                strings.people(reservation.guests),
                name,
              ].join(' · '),
              style: texts.name,
            ),
            RealmSelectableText(reservation.phone),
            if (reservation.email case final email?) RealmSelectableText(email),
            if (note != null) Text(note),
            Text(
              [
                strings.status(status),
                if (status == .accepted || status == .arrived)
                  if (table == null)
                    strings.noTable
                  else
                    strings.table(table.table),
              ].join(' · '),
              style: texts.small,
            ),
            if (reservation.message case final message?)
              Text(
                strings.told(message),
                key: ValueKey('tavern_reservations_admin_told_$id'),
                style: message.state == .failed
                    ? texts.small.copyWith(color: context.colors.danger)
                    : texts.small,
              ),
            if (status != .cancelled)
              Wrap(
                alignment: .end,
                spacing: 8,
                runSpacing: 8,
                children: switch (status) {
                  .requested => [
                    decline,
                    button(
                      'accept',
                      strings.accept,
                      () => _accept(context),
                      isMain: true,
                    ),
                  ],
                  .accepted => [
                    decline,
                    button(
                      'table',
                      strings.changeTable,
                      () => _accept(context),
                    ),
                    button(
                      'arrived',
                      strings.isHere,
                      () => _answer(context, .arrived, keepTable),
                      isMain: true,
                    ),
                  ],
                  .arrived => [
                    button(
                      'back',
                      strings.notHere,
                      () => _answer(context, .accepted, keepTable),
                    ),
                  ],
                  _ => [
                    button(
                      'accept',
                      strings.acceptAfterAll,
                      () => _accept(context),
                    ),
                  ],
                },
              ),
          ],
        ),
      ),
    );
  }
}
