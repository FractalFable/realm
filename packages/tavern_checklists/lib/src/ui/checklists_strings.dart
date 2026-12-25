import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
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
    actions: 'Change',
    delete: 'Delete',
    deleteQuestion: 'This also deletes the record of who has done what.',
    cancel: 'Cancel',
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
    actions: 'Spremeni',
    delete: 'Izbriši',
    deleteQuestion: 'Izbriše se tudi zapis o tem, kdo je kaj opravil.',
    cancel: 'Prekliči',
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
    required this.actions,
    required this.delete,
    required this.deleteQuestion,
    required this.cancel,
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
  final String actions;
  final String delete;
  final String deleteQuestion;
  final String cancel;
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

  /// Such as `16:00`, or `Mon 16:00` if [time] is not on the day of [now]. Both
  /// are [wallClock] times.
  String time(DateTime time, {required DateTime now}) {
    final clock = DateFormat('HH:mm').format(time);
    return DateUtils.isSameDay(time, now)
        ? clock
        : '${days[time.weekday - 1]} $clock';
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

  /// What to tell people about [error].
  String explain(ApiError error) => switch (error.code) {
    .notFound => gone,
    .conflict => closed,
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
