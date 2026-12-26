import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

import '../cubit/events_admin_cubit.dart';
import 'events_admin_controls.dart';
import 'events_admin_strings.dart';
import 'save_dialog.dart';

/// Opens the form for [event], or for a new one on the day of [now].
///
/// Needs an [EventsAdminCubit] above [context].
Future<void> editEvent(
  BuildContext context, {
  required DateTime now,
  EventDto? event,
}) {
  final cubit = context.read<EventsAdminCubit>();
  return showRealmDialog(
    context: context,
    canDismiss: false, // A stray tap would lose what is typed.
    builder: (_) => _EventForm(
      event: event,
      now: now,
      languages: cubit.languages,
      send: (request) => cubit.change((events) => events.saveEvent(request)),
    ),
  );
}

class _EventForm extends StatefulWidget {
  const _EventForm({
    required this.event,
    required this.now,
    required this.languages,
    required this.send,
  });

  final EventDto? event;
  final DateTime now;
  final Set<GuestLanguage> languages;
  final Future<ApiResult<void>> Function(SaveEventRequest request) send;

  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  late final _languages = {...widget.languages};
  late final _title = TextEditors(widget.event?.title);
  late final _description = TextEditors(widget.event?.description);
  late final _starts = TextEditingController(text: widget.event?.time.starts);
  late final _ends = TextEditingController(text: widget.event?.time.ends);
  late DateTime _day = widget.event?.time.day ?? widget.now;
  late bool _isPublished = widget.event?.isPublished ?? true;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _starts.dispose();
    _ends.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final day = await showRealmDatePicker(
      context: context,
      initial: _day,
      first: DateTime(2000),
      last: DateTime(widget.now.year + 10, 12, 31),
    );
    if (day != null && mounted) {
      setState(() => _day = day);
    }
  }

  Future<ApiResult<void>> _send() => widget.send(
    .new(
      id: widget.event?.id,
      title: _title.value!,
      description: _description.value,
      time: EventTime(
        day: _day,
        startsAt: parseTypedTime(_starts.text)!,
        endsAt: parseTypedTime(_ends.text),
      ),
      isPublished: _isPublished,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final strings = EventsAdminStrings.of(context);
    return SaveDialog(
      title: widget.event == null ? strings.addEvent : strings.editEvent,
      send: _send,
      fields: [
        ...titleFields(strings, _title, languages: _languages),
        MoreLanguages(
          prefix: 'tavern_events_admin',
          shown: _languages,
          onAdd: (language) => setState(() => _languages.add(language)),
        ),
        eventsControl(
          'day_button',
          (key) => RealmButton.outline(
            key: key,
            icon: const Icon(RealmIcons.calendar),
            onPressed: _pickDay,
            child: Text('${strings.day}: ${strings.date(_day)}'),
          ),
        ),
        for (final (id, label, controller, isOptional) in [
          ('starts', strings.starts, _starts, false),
          ('ends', strings.ends, _ends, true),
        ])
          EventsTextField(
            id: id,
            label: label,
            controller: controller,
            keyboardType: .datetime,
            validator: (text) =>
                isOptional && text.trim().isEmpty ||
                    parseTypedTime(text) != null
                ? null
                : strings.invalidTime,
          ),
        ...descriptionFields(strings, _description, languages: _languages),
        PublishedSwitch(
          value: _isPublished,
          onChanged: (value) => setState(() => _isPublished = value),
        ),
      ],
    );
  }
}

/// Whether guests can see something.
class PublishedSwitch extends StatelessWidget {
  /// Creates the switch.
  const PublishedSwitch({
    required this.value,
    required this.onChanged,
    super.key,
  });

  /// Whether they can now.
  final bool value;

  /// Called with the new value.
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => eventsControl(
    'published_switch',
    (key) => RealmSwitchTile(
      key: key,
      padding: EdgeInsets.zero,
      title: Text(EventsAdminStrings.of(context).isPublished),
      value: value,
      onChanged: onChanged,
    ),
  );
}
