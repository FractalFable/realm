import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/my_reservations_cubit.dart';
import '../cubit/reservation_form_cubit.dart';
import 'reservation_strings.dart';

/// What a guest fills in to ask for a table. Needs a [ReservationFormCubit] and
/// a [MyReservationsCubit] above it.
class ReservationForm extends StatefulWidget {
  /// Creates an empty form.
  const ReservationForm({
    required this.strings,
    required this.onStarted,
    required this.onSent,
    super.key,
  });

  /// The texts.
  final ReservationStrings strings;

  /// Called whenever the guest changes or sends something. From then on, only
  /// [onSent] may take the form away.
  final VoidCallback onStarted;

  /// Called once staff have the wish.
  final VoidCallback onSent;

  @override
  State<ReservationForm> createState() => _ReservationFormState();
}

class _ReservationFormState extends State<ReservationForm>
    with AutomaticKeepAliveClientMixin {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _note = TextEditingController();
  DateTime? _date;
  int? _time;
  int _guests = 2;
  bool _hasTried = false;

  /// A list drops what is out of sight, with everything that was typed.
  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _send(DateTime? at) async {
    widget.onStarted();
    setState(() => _hasTried = true);
    if (at == null) {
      return;
    }
    final form = context.read<ReservationFormCubit>();
    final mine = context.read<MyReservationsCubit>();
    // It does nothing while something is wrong, and the form says what.
    final isSent = await form.send(
      at: at,
      guests: _guests,
      name: _name.text,
      phone: _phone.text,
      email: _email.text,
      note: _note.text,
      language: widget.strings.language,
    );
    if (isSent) {
      if (mounted) {
        widget.onSent();
      }
    } else {
      // The next answer may show that it did arrive. See the listener below.
      unawaited(mine.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final strings = widget.strings;
    final cubit = context.watch<ReservationFormCubit>();
    return switch (cubit.state) {
      ReservationFormLoading() => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(child: RealmSpinner(semanticsLabel: strings.loading)),
      ),
      ReservationFormFailure(:final error) => Column(
        spacing: 16,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              // Nothing was sent yet.
              error.code == .rateLimited ? strings.tooOften : strings.failed,
              textAlign: .center,
            ),
          ),
          Semantics(
            identifier: 'tavern_reservations_retry_button',
            child: RealmButton(
              key: const ValueKey('tavern_reservations_retry_button'),
              onPressed: () => unawaited(cubit.load()),
              child: Text(strings.retry),
            ),
          ),
        ],
      ),
      ReservationFormReady(days: []) => Text(strings.noDays),
      final ReservationFormReady ready =>
        BlocListener<MyReservationsCubit, MyReservationsState>(
          listener: (_, _) {
            if (cubit.noticeArrival()) {
              widget.onSent();
            }
          },
          child: _fields(ready, strings),
        ),
    };
  }

  Widget _fields(ReservationFormReady ready, ReservationStrings strings) {
    final canType = !ready.isSending;
    // The server may have taken away what the guest had chosen.
    final day = ready.days.where((day) => day.date == _date).firstOrNull;
    final time = (day?.times.contains(_time) ?? false) ? _time : null;
    final at = day == null || time == null
        ? null
        : day.date.add(Duration(minutes: time));
    final note = normalizeOrderNote(_note.text);
    final hasEmail = ready.channels.contains(MessageChannel.email);
    final hasSms = ready.channels.contains(MessageChannel.sms);
    String? ifTried(String error, {required bool isBad}) =>
        _hasTried && isBad ? error : null;
    return Column(
      crossAxisAlignment: .start,
      children: [
        _choice<DateTime>(
          'day_field',
          label: strings.day,
          value: day?.date,
          error: ifTried(strings.choose, isBad: day == null),
          items: {
            for (final day in ready.days) day.date: strings.date(day.date),
          },
          onChanged: canType ? (date) => _date = date : null,
        ),
        if (day != null)
          _choice<int>(
            'time_field',
            label: strings.time,
            value: time,
            error: ifTried(strings.choose, isBad: time == null),
            items: {
              for (final time in day.times)
                time: OpeningPeriod.formatTime(time),
            },
            onChanged: canType ? (time) => _time = time : null,
          ),
        _choice<int>(
          'guests_field',
          label: strings.guests,
          help: strings.more,
          value: _guests,
          items: {
            for (var count = 1; count <= maxReservationGuests; count++)
              count: '$count',
          },
          onChanged: canType ? (count) => _guests = count : null,
        ),
        _text(
          'name_field',
          _name,
          label: strings.name,
          isEnabled: canType,
          keyboard: .name,
          autofill: AutofillHints.name,
          error: ifTried(
            strings.badName,
            isBad: normalizeReservationName(_name.text) == null,
          ),
        ),
        _text(
          'phone_field',
          _phone,
          label: strings.phone,
          help: hasSms && !hasEmail ? strings.phoneHelp : null,
          isEnabled: canType,
          keyboard: .phone,
          autofill: AutofillHints.telephoneNumber,
          error: ifTried(
            strings.badPhone,
            isBad: normalizePhone(_phone.text) == null,
          ),
        ),
        if (hasEmail)
          _text(
            'email_field',
            _email,
            label: strings.email,
            help: hasSms ? strings.emailOrTextHelp : strings.emailHelp,
            isEnabled: canType,
            keyboard: .emailAddress,
            autofill: AutofillHints.email,
            error: ifTried(
              strings.badEmail,
              isBad:
                  _email.text.trim().isNotEmpty &&
                  normalizeGuestEmail(_email.text) == null,
            ),
          ),
        _text(
          'note_field',
          _note,
          label: strings.note,
          help: strings.noteHelp,
          isEnabled: canType,
          keyboard: .text,
          error: note == null || isOrderNoteShort(note)
              ? null
              : strings.badNote,
        ),
        Text(ready.channels.isEmpty ? strings.privacy : strings.privacySent),
        const SizedBox(height: 16),
        if (ready.refusal case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                strings.explain(error),
                key: const ValueKey('tavern_reservations_message'),
                style: TextStyle(color: context.colors.danger),
              ),
            ),
          ),
        Semantics(
          identifier: 'tavern_reservations_send_button',
          child: RealmButton(
            key: const ValueKey('tavern_reservations_send_button'),
            onPressed: canType ? () => unawaited(_send(at)) : null,
            child: Text(canType ? strings.send : strings.sending),
          ),
        ),
      ],
    );
  }

  Widget _choice<T>(
    String name, {
    required String label,
    required T? value,
    required Map<T, String> items,
    required void Function(T value)? onChanged,
    String? help,
    String? error,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Semantics(
      identifier: 'tavern_reservations_$name',
      child: RealmSelect<T>(
        key: ValueKey('tavern_reservations_$name'),
        value: value,
        label: label,
        helper: help,
        error: error,
        options: [
          for (final MapEntry(:key, :value) in items.entries)
            RealmOption(value: key, child: Text(value)),
        ],
        onChanged: onChanged == null
            ? null
            : (value) {
                widget.onStarted();
                setState(() => onChanged(value));
              },
      ),
    ),
  );

  Widget _text(
    String name,
    TextEditingController controller, {
    required String label,
    required bool isEnabled,
    required TextInputType keyboard,
    required String? error,
    String? help,
    String? autofill,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Semantics(
      identifier: 'tavern_reservations_$name',
      child: RealmTextField(
        key: ValueKey('tavern_reservations_$name'),
        controller: controller,
        enabled: isEnabled,
        keyboardType: keyboard,
        autofillHints: [?autofill],
        label: label,
        helper: help,
        error: error,
        onChanged: (_) {
          widget.onStarted();
          setState(() {});
        },
      ),
    ),
  );
}
