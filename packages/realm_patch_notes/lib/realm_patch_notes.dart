/// What is new in each version of an app, and how its versions are called.
library;

import 'dart:convert';

/// What kind of change a [PatchNote] tells about, in the order of the list.
enum PatchNoteKind {
  /// Something that was not there before.
  added('New'),

  /// Something that works or looks better now.
  better('Better'),

  /// Something that was wrong.
  fixed('Fixed');

  const PatchNoteKind(this.label);

  /// The word for players, which also begins a line in a file.
  final String label;
}

/// One thing that players notice.
typedef PatchNote = ({PatchNoteKind kind, String text});

/// The notes of one change, from one file.
class const PatchChange({
  /// The name of the file, such as `2027-01-01_patch_notes`.
  required final String id,
  required final List<PatchNote> notes,
}) {
  /// Reads the file `<id>.txt`. Each line is a note, such as `New: Patch notes.`
  ///
  /// Throws a [FormatException] that says what is wrong.
  factory parse(String id, String text) {
    if (_dayOf(id) == null) {
      throw FormatException(
        '$id: the name has to begin with a day, such as 2027-01-31_dice',
      );
    }
    final notes = [
      for (final line in const LineSplitter().convert(text))
        if (line.trim().isNotEmpty) _note(id, line.trim()),
    ];
    if (notes.isEmpty) throw FormatException('$id: there is no note in it');
    return PatchChange(id: id, notes: notes);
  }

  static PatchNote _note(String id, String line) {
    for (final kind in PatchNoteKind.values) {
      final start = '${kind.label}: ';
      if (line.startsWith(start) && line.length > start.length) {
        return (kind: kind, text: line.substring(start.length).trim());
      }
    }
    final labels = PatchNoteKind.values.map((kind) => '"${kind.label}: "');
    throw FormatException(
      '$id: a line has to begin with ${labels.join(' or ')}, not "$line"',
    );
  }

  /// The day in [id], at midnight UTC, or `null` if there is no such day.
  static DateTime? _dayOf(String id) {
    final match = RegExp(r'^(\d{4}-\d\d-\d\d)_[a-z0-9_]+$').firstMatch(id);
    final day = match == null ? null : DateTime.tryParse('${match[1]}T00:00Z');
    // Otherwise the 31st of February would be a day in March.
    return day != null && id.startsWith(day.toIso8601String().substring(0, 10))
        ? day
        : null;
  }

  /// The day of the change, at midnight UTC.
  DateTime get day => _dayOf(id)!;
}

/// All changes of one day.
class const PatchDay({
  /// At midnight UTC.
  required final DateTime day,
  required final List<PatchChange> changes,
}) {
  /// What the day is called, such as `2027.1.31`.
  String get name => '${day.year}.${day.month}.${day.day}';

  /// The notes of all [changes], what is new first.
  List<PatchNote> get notes => [
    for (final kind in PatchNoteKind.values)
      for (final change in changes)
        for (final note in change.notes)
          if (note.kind == kind) note,
  ];
}

/// The patch notes of an app, which also give its version a name.
class const PatchNotes._(
  /// The newest first.
  final List<PatchDay> days,
) {
  factory of(Iterable<PatchChange> changes) {
    final sorted = [...changes]..sort((a, b) => a.id.compareTo(b.id));
    final days = <DateTime, List<PatchChange>>{};
    for (final change in sorted.reversed) {
      (days[change.day] ??= []).add(change);
    }
    return PatchNotes._([
      for (final MapEntry(:key, :value) in days.entries)
        PatchDay(day: key, changes: value.reversed.toList()),
    ]);
  }

  /// Reads what [toJson] wrote.
  factory fromJson(Map<String, Object?> json) => .of([
    for (final MapEntry(:key, :value) in json.entries)
      PatchChange.parse(key, value! as String),
  ]);

  /// The text of each change.
  Map<String, String> toJson() => {
    for (final day in days)
      for (final change in day.changes)
        change.id: [
          for (final (:kind, :text) in change.notes) '${kind.label}: $text',
        ].join('\n'),
  };

  /// What this version is called: its newest day, such as `2027.1.31`, and from
  /// the second change of that day on also their number, such as `2027.1.31.2`.
  ///
  /// `null` without any notes.
  String? get version => switch (days.firstOrNull) {
    null => null,
    PatchDay(:final name, changes: [_]) => name,
    PatchDay(:final name, :final changes) => '$name.${changes.length}',
  };
}
