import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/current_round.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum ChecklistsStrings {
  en(
    title: 'Checklists',
    loading: 'Loading the checklists',
    retry: 'Try again',
    outdated: 'We cannot reach the server. This may be out of date.',
    empty: 'There are no checklists yet. An admin can add them.',
    emptyAdmin: 'There are no checklists yet. Add the first one, such as Opening or Cleaning.',
    actions: 'Change',
    add: 'Add checklist',
    edit: 'Edit',
    delete: 'Delete',
    deleteQuestion: 'This also deletes the record of who has done what.',
    save: 'Save',
    cancel: 'Cancel',
    saving: 'Saving',
    name: 'Name, such as Opening',
    tasks: 'Tasks',
    tasksHint: 'One on each line, in the order to do them.',
    onDays: 'Days',
    starts: 'From',
    ends: 'To',
    repeat: 'Repeat',
    once: 'Once',
    nextDay: 'Ends the next day.',
    invalidName: 'Enter up to $maxChecklistNameLength characters.',
    invalidTasks:
        'Enter 1 to $maxChecklistTasks different tasks of up to $maxChecklistTaskLength characters.',
    invalidTime: 'Such as 16:00',
    invalidRepeat: 'This is longer than the time from start to end.',
    noDays: 'Pick a day.',
    taken: 'There is already a checklist with this name.',
    history: 'Earlier days',
    previousDay: 'Day before',
    nextDayButton: 'Day after',
    nothingThatDay: 'Nothing is recorded for that day.',
    notDone: 'Not done',
    close: 'Close',
    nothingDue: 'Nothing to do right now.',
    done: 'Done',
    later: 'Later',
    closed: 'The checklist has changed. Look at it again.',
    gone: 'Someone else has deleted this.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
    days: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  ),
  sl(
    title: 'Opravila',
    loading: 'Nalaganje opravil',
    retry: 'Poskusi znova',
    outdated: 'Strežnik ni dosegljiv. To je morda zastarelo.',
    empty: 'Seznamov opravil še ni. Doda jih lahko skrbnik.',
    emptyAdmin: 'Seznamov opravil še ni. Dodajte prvega, na primer Odpiranje ali Čiščenje.',
    actions: 'Spremeni',
    add: 'Dodaj seznam',
    edit: 'Uredi',
    delete: 'Izbriši',
    deleteQuestion: 'Izbriše se tudi zapis o tem, kdo je kaj opravil.',
    save: 'Shrani',
    cancel: 'Prekliči',
    saving: 'Shranjevanje',
    name: 'Ime, na primer Odpiranje',
    tasks: 'Opravila',
    tasksHint: 'Vsako v svoji vrstici, po vrstnem redu.',
    onDays: 'Dnevi',
    starts: 'Od',
    ends: 'Do',
    repeat: 'Ponavljanje',
    once: 'Enkrat',
    nextDay: 'Konča se naslednji dan.',
    invalidName: 'Vnesite največ $maxChecklistNameLength znakov.',
    invalidTasks:
        'Vnesite od 1 do $maxChecklistTasks različnih opravil, dolgih največ $maxChecklistTaskLength znakov.',
    invalidTime: 'Na primer 16:00',
    invalidRepeat: 'To je dlje kot čas od začetka do konca.',
    noDays: 'Izberite dan.',
    taken: 'Seznam s tem imenom že obstaja.',
    history: 'Prejšnji dnevi',
    previousDay: 'Dan prej',
    nextDayButton: 'Dan pozneje',
    nothingThatDay: 'Za ta dan ni zapisov.',
    notDone: 'Ni opravljeno',
    close: 'Zapri',
    nothingDue: 'Trenutno ni ničesar za opraviti.',
    done: 'Opravljeno',
    later: 'Pozneje',
    closed: 'Seznam se je spremenil. Znova ga poglejte.',
    gone: 'To je nekdo že izbrisal.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
    days: ['pon.', 'tor.', 'sre.', 'čet.', 'pet.', 'sob.', 'ned.'],
  );

  const ChecklistsStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.outdated,
    required this.empty,
    required this.emptyAdmin,
    required this.actions,
    required this.add,
    required this.edit,
    required this.delete,
    required this.deleteQuestion,
    required this.save,
    required this.cancel,
    required this.saving,
    required this.name,
    required this.tasks,
    required this.tasksHint,
    required this.onDays,
    required this.starts,
    required this.ends,
    required this.repeat,
    required this.once,
    required this.nextDay,
    required this.invalidName,
    required this.invalidTasks,
    required this.invalidTime,
    required this.invalidRepeat,
    required this.noDays,
    required this.taken,
    required this.history,
    required this.previousDay,
    required this.nextDayButton,
    required this.nothingThatDay,
    required this.notDone,
    required this.close,
    required this.nothingDue,
    required this.done,
    required this.later,
    required this.closed,
    required this.gone,
    required this.unreachable,
    required this.failed,
    required this.days,
  });

  final String title;
  final String loading;
  final String retry;
  final String outdated;
  final String empty;
  final String emptyAdmin;
  final String actions;
  final String add;
  final String edit;
  final String delete;
  final String deleteQuestion;
  final String save;
  final String cancel;
  final String saving;
  final String name;
  final String tasks;
  final String tasksHint;
  final String onDays;
  final String starts;
  final String ends;
  final String repeat;
  final String once;
  final String nextDay;
  final String invalidName;
  final String invalidTasks;
  final String invalidTime;
  final String invalidRepeat;
  final String noDays;
  final String taken;
  final String history;
  final String previousDay;
  final String nextDayButton;
  final String nothingThatDay;
  final String notDone;
  final String close;
  final String nothingDue;
  final String done;
  final String later;
  final String closed;
  final String gone;
  final String unreachable;
  final String failed;

  /// From Monday, in short.
  final List<String> days;

  /// The texts in the language of the device, or in English.
  static ChecklistsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Such as `Mon 22. 6.`
  String date(DateTime day) =>
      '${days[day.weekday - 1]} ${DateFormat('d. M.').format(day)}';

  /// Such as `16:00`, or `Mon 16:00` if [time] is not on the day of [now]. Both
  /// are [wallClock] times.
  String time(DateTime time, {required DateTime now}) {
    final clock = DateFormat('HH:mm').format(time);
    final isToday =
        (time.year, time.month, time.day) == (now.year, now.month, now.day);
    return isToday ? clock : '${days[time.weekday - 1]} $clock';
  }

  /// How far [round] is, such as `By 17:00 · 1 of 3`.
  String progress(CurrentRound round, {required DateTime now}) {
    final end = time(round.round.endsAt, now: now);
    final count = round.checklist.tasks.length;
    return switch (this) {
      en =>
        '${round.isLate ? 'Late, was due by' : 'By'} $end · '
            '${round.doneTasks} of $count',
      sl =>
        '${round.isLate ? 'Zamuja, rok je bil' : 'Do'} $end · '
            '${round.doneTasks} od $count',
    };
  }

  /// When a checklist begins, such as `From Mon 16:00`.
  String from(DateTime start, {required DateTime now}) => switch (this) {
    en => 'From ${time(start, now: now)}',
    sl => 'Od ${time(start, now: now)}',
  };

  /// How often a checklist repeats, such as `Every 2 h`.
  String every(int? minutes) {
    if (minutes == null) {
      return once;
    }
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    final length = [
      if (hours > 0) '$hours h',
      if (rest > 0) '$rest min',
    ].join(' ');
    return switch (this) {
      en => 'Every $length',
      sl => 'Na $length',
    };
  }

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .notFound => gone,
    .conflict when error.fieldErrors['name'] == 'taken' => taken,
    .conflict => closed,
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
