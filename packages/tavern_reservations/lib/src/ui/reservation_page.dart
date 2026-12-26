import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/my_reservations_cubit.dart';
import '../cubit/reservation_form_cubit.dart';
import 'reservation_form.dart';
import 'reservation_strings.dart';

/// Where guests ask for a table, and see what staff answered. Needs a
/// [MyReservationsCubit] and a [ReservationFormCubit] above it.
class ReservationPage extends StatefulWidget {
  /// Creates the page in the language [languageCode].
  const ReservationPage({
    required this.languageCode,
    required this.takesNew,
    super.key,
  });

  /// Language of the texts, such as `sl`.
  final String languageCode;

  /// Whether guests can ask for a table now.
  final bool takesNew;

  @override
  State<ReservationPage> createState() => _ReservationPageState();
}

class _ReservationPageState extends State<ReservationPage> {
  /// Whether the guest is asking for a table. Then the form stays until staff
  /// have the wish, whatever turns out about other reservations meanwhile.
  bool _isAsking = false;

  void _setAsking(bool isAsking) {
    if (_isAsking != isAsking) {
      setState(() => _isAsking = isAsking);
    }
  }

  Future<void> _cancel(
    MyReservationDto reservation,
    ReservationStrings strings,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<MyReservationsCubit>();
    final isSure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(strings.cancelTitle),
        content: Text(strings.moment(reservation.at)),
        actions: [
          Semantics(
            identifier: 'tavern_reservations_cancel_no',
            child: TextButton(
              key: const ValueKey('tavern_reservations_cancel_no'),
              onPressed: () => Navigator.pop(context, false),
              child: Text(strings.cancelNo),
            ),
          ),
          Semantics(
            identifier: 'tavern_reservations_cancel_yes',
            child: FilledButton(
              key: const ValueKey('tavern_reservations_cancel_yes'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.cancelYes),
            ),
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      final error = await cubit.cancel(reservation.token);
      if (error != null && messenger.mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(strings.explainCancel(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ReservationStrings.fromCode(widget.languageCode);
    final mine = context.watch<MyReservationsCubit>().state;
    final hasForm = _isAsking || mine.next == null;
    return Scaffold(
      appBar: AppBar(
        leading: Semantics(
          identifier: 'tavern_reservations_back_button',
          child: IconButton(
            key: const ValueKey('tavern_reservations_back_button'),
            tooltip: strings.back,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        title: Text(strings.title),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            key: const ValueKey('tavern_reservations_list'),
            padding: const EdgeInsets.all(16),
            children: [
              if (mine.reservations.isNotEmpty) ...[
                Semantics(
                  header: true,
                  child: Text(
                    strings.yours,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: 8),
                for (final reservation in mine.reservations)
                  _card(
                    reservation,
                    strings,
                    isCancelling: mine.cancelling.contains(reservation.token),
                  ),
                if (mine.next != null) Text(strings.follow),
                const SizedBox(height: 24),
              ],
              if (!widget.takesNew)
                Text(strings.noDays)
              else if (hasForm)
                ReservationForm(
                  // Keeps what was typed when something above it changes.
                  key: const ValueKey('tavern_reservations_form'),
                  strings: strings,
                  onStarted: () => _setAsking(true),
                  onSent: () => _setAsking(false),
                )
              else
                Align(
                  alignment: .centerLeft,
                  child: Semantics(
                    identifier: 'tavern_reservations_another_button',
                    child: OutlinedButton(
                      key: const ValueKey('tavern_reservations_another_button'),
                      onPressed: () => _setAsking(true),
                      child: Text(strings.another),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(
    MyReservationDto reservation,
    ReservationStrings strings, {
    required bool isCancelling,
  }) => Card.outlined(
    key: ValueKey(reservation.token),
    margin: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: .stretch,
      children: [
        ListTile(
          leading: Icon(switch (reservation.status) {
            .requested => Icons.schedule,
            .accepted || .arrived => Icons.check_circle_outline,
            .declined || .cancelled => Icons.cancel_outlined,
          }),
          title: Text(
            '${strings.moment(reservation.at)} · '
            '${strings.people(reservation.guests)}',
          ),
          subtitle: Semantics(
            liveRegion: true,
            child: Text(strings.status(reservation.status)),
          ),
        ),
        // Below the text, which would have no room beside it on a small phone.
        if (reservation.status.isOpen)
          Align(
            alignment: .centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Semantics(
                identifier: 'tavern_reservations_cancel_button',
                child: TextButton(
                  key: ValueKey(('cancel', reservation.token)),
                  onPressed: isCancelling
                      ? null
                      : () => unawaited(_cancel(reservation, strings)),
                  child: Text(strings.cancel),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
