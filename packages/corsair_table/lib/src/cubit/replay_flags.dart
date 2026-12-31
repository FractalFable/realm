import 'package:flutter/foundation.dart';

/// What a replay that plays by itself does when it gets to a flag.
enum ReplayFlagStop {
  /// Stops until somebody plays it again.
  pause,

  /// Shows the step for longer, and goes on by itself.
  wait,

  /// Goes on as if there was no flag.
  none,
}

/// A step of a replay at which something happens while the replay plays by
/// itself.
@immutable
class const ReplayFlag({
  required final int step,
  final ReplayFlagStop stop = .pause,

  /// How fast the replay plays from here on, one of [speeds].
  /// `null` changes nothing.
  final num? speed,

  /// What is shown on the table here, or empty.
  final String note = '',
}) {
  /// Decodes what [toJson] wrote. Throws for something else.
  factory ReplayFlag.fromJson(Map<String, Object?> json) => ReplayFlag(
    step: json['step']! as int,
    stop: .values.byName(json['stop']! as String),
    speed: switch (json['speed']) {
      final num speed when !speeds.contains(speed) => throw FormatException(
        'Not a speed: $speed',
      ),
      final speed => speed as num?,
    },
    note: json['note'] as String? ?? '',
  );

  /// How fast a replay can play, in the order in which a button goes through
  /// them.
  static const List<num> speeds = [1, 2, 0.5];

  /// How long [ReplayFlagStop.wait] holds the replay.
  static const waitTime = Duration(seconds: 3);

  /// How long that is where revealed cards take [toRead] to be read.
  static Duration waitFor(Duration toRead) =>
      toRead > waitTime ? toRead : waitTime;

  /// How long a [note] can be.
  static const maxNoteLength = 200;

  /// Encodes this flag to JSON.
  Map<String, Object?> toJson() => {
    'step': step,
    'stop': stop.name,
    'speed': ?speed,
    if (note.isNotEmpty) 'note': note,
  };

  @override
  bool operator ==(Object other) =>
      other is ReplayFlag &&
      other.step == step &&
      other.stop == stop &&
      other.speed == speed &&
      other.note == note;

  @override
  int get hashCode => Object.hash(step, stop, speed, note);
}

/// The flags of a replay, in order, with at most one at each step.
@immutable
class ReplayFlags {
  /// Creates the flags. Of two at one step, the last one counts.
  ReplayFlags(Iterable<ReplayFlag> flags)
    : all = List.unmodifiable(
        {for (final flag in flags) flag.step: flag}.values.toList()
          ..sort((a, b) => a.step.compareTo(b.step)),
      );

  const ReplayFlags._none() : all = const [];

  /// No flags.
  static const none = ReplayFlags._none();

  /// For how many steps a note stays while the replay plays on.
  static const noteSteps = 4;

  /// Every flag, in order.
  final List<ReplayFlag> all;

  /// The flag at [step], or `null`.
  ReplayFlag? at(int step) =>
      all.where((flag) => flag.step == step).firstOrNull;

  /// The flag that says how fast the replay plays at [step], or `null`.
  ReplayFlag? speedAt(int step) =>
      all.where((flag) => flag.step <= step && flag.speed != null).lastOrNull;

  /// The note to read at [step]. While the replay [isPlaying], one step is too
  /// short for it, so it stays until the next note, or for [noteSteps].
  String? noteAt(int step, {required bool isPlaying}) => all
      .where(
        (flag) =>
            flag.note.isNotEmpty &&
            flag.step <= step &&
            step - flag.step < (isPlaying ? noteSteps : 1),
      )
      .lastOrNull
      ?.note;

  /// These with [flag] instead of the one at its step.
  ReplayFlags put(ReplayFlag flag) => ReplayFlags([...all, flag]);

  /// These without the one at [step].
  ReplayFlags without(int step) =>
      ReplayFlags(all.where((flag) => flag.step != step));

  @override
  bool operator ==(Object other) =>
      other is ReplayFlags && listEquals(other.all, all);

  @override
  int get hashCode => Object.hashAll(all);
}

/// How fast a replay plays. What the player chooses counts until the replay gets
/// to a flag with a speed, or back before the one that it has passed.
class ReplaySpeed {
  /// The flag that said it last, and what the player has chosen where none does.
  ReplayFlag? _flag;
  num _own = 1;

  /// The speed at [step] of a replay with [flags], if it was [now] until then.
  num at(ReplayFlags? flags, int step, num now) {
    final old = _flag;
    final flag = _flag = flags?.speedAt(step);
    return flag?.step == old?.step && flag?.speed == old?.speed
        ? now
        : flag?.speed ?? _own;
  }

  /// The speed after [now], which the player chooses with it.
  num next(num now) {
    const speeds = ReplayFlag.speeds;
    final speed = speeds[(speeds.indexOf(now) + 1) % speeds.length];
    if (_flag == null) _own = speed;
    return speed;
  }
}
