import 'package:flutter/foundation.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'current_round.dart';

/// What is known about the checklists.
@immutable
sealed class ChecklistsState {
  const ChecklistsState();

  /// How many checklists wait for staff now.
  int get waiting => 0;
}

/// The checklists are on their way.
final class ChecklistsLoading extends ChecklistsState {
  /// Creates a loading state.
  const ChecklistsLoading();
}

/// The checklists never arrived.
final class ChecklistsFailure extends ChecklistsState {
  /// Creates a failure caused by [error].
  const ChecklistsFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is ChecklistsFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The checklists as they are [now].
final class ChecklistsReady extends ChecklistsState {
  /// Creates a ready state.
  ChecklistsReady(
    this.all, {
    required this.now,
    this.isOutdated = false,
    Map<TaskKey, bool> sending = const {},
  }) : sending = Map.unmodifiable(sending);

  /// What the server said last.
  final ChecklistsDto all;

  /// The venue's [wallClock], to the minute.
  final DateTime now;

  /// Whether the server could not be reached since.
  final bool isOutdated;

  /// The tasks that are being ticked off right now, or, with `false`, taken
  /// back.
  final Map<TaskKey, bool> sending;

  /// The rounds that staff can work on now, those that end first at the top.
  late final List<CurrentRound> current = List.unmodifiable(
    <CurrentRound>[
      for (final checklist in all.checklists)
        ?CurrentRound.of(checklist, all.ticks, now),
    ]..sort((a, b) => a.round.endsAt.compareTo(b.round.endsAt)),
  );

  /// The checklists without a [current] round, with their next one. Those that
  /// begin first are at the top.
  late final List<(ChecklistDto, ChecklistRound)> later = () {
    final open = {for (final round in current) round.checklist.id};
    return List<(ChecklistDto, ChecklistRound)>.unmodifiable(
      <(ChecklistDto, ChecklistRound)>[
        for (final checklist in all.checklists)
          if (!open.contains(checklist.id))
            (checklist, checklist.schedule.nextAfter(now)),
      ]..sort((a, b) => a.$2.startsAt.compareTo(b.$2.startsAt)),
    );
  }();

  @override
  int get waiting => current.where((round) => !round.isDone).length;

  @override
  bool operator ==(Object other) =>
      other is ChecklistsReady &&
      other.all == all &&
      other.now == now &&
      other.isOutdated == isOutdated &&
      mapEquals(other.sending, sending);

  @override
  int get hashCode => Object.hash(all, now, isOutdated, sending.length);
}
