import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// A run in the online arena, with what is on offer in it now. The seed stays on
/// the server, or players could work out what comes next.
@immutable
class OnlineArenaRunDto {
  /// Creates an [OnlineArenaRunDto].
  OnlineArenaRunDto({
    required this.id,
    required this.run,
    List<String> leaderIds = const [],
    List<String> cardIds = const [],
    this.tier = .normal,
  }) : leaderIds = List.unmodifiable(leaderIds),
       cardIds = List.unmodifiable(cardIds);

  /// Decodes an [OnlineArenaRunDto] from JSON.
  factory OnlineArenaRunDto.fromJson(Map<String, Object?> json) =>
      OnlineArenaRunDto(
        id: json['id']! as String,
        run: ArenaRun.fromJson({
          ...Map<String, Object?>.from(json['run']! as Map),
          'seed': 0,
        }),
        leaderIds: (json['leaderIds']! as List<Object?>).cast<String>(),
        cardIds: (json['cardIds']! as List<Object?>).cast<String>(),
        tier:
            ArenaTier.values.asNameMap()[json['tier']] ??
            (throw ArgumentError.value(
              json['tier'],
              'tier',
              'Unknown ArenaTier.',
            )),
      );

  /// Which run of the player this is.
  final String id;

  /// How far it is. Its seed is always 0 for the player.
  final ArenaRun run;

  /// The Leaders to choose from, while there is none.
  final List<String> leaderIds;

  /// The cards to choose from, in the draft and after a match.
  final List<String> cardIds;

  /// How special the best one of [cardIds] is.
  final ArenaTier tier;

  /// Encodes this run to JSON, without its seed.
  Map<String, Object?> toJson() => {
    'id': id,
    'run': run.toJson()..remove('seed'),
    'leaderIds': leaderIds,
    'cardIds': cardIds,
    'tier': tier.name,
  };
}

/// Everything that a player has to know about their online arena.
@immutable
class const OnlineArenaDto({
  /// The current run, also once it is over, or `null` before the first one.
  final OnlineArenaRunDto? run,

  /// The most matches that the player has won in one online run.
  final int? best,

  /// Whether the last run needs cards that the server no longer has, so that it
  /// cannot go on.
  final bool isLost = false,

  /// How long the player has waited for an opponent, or `null` if they do not.
  /// Not a point in time, because the clocks of devices differ.
  final int? waitedMs,

  /// The match of this run that goes on now.
  final String? matchId,
}) {
  /// Decodes an [OnlineArenaDto] from JSON.
  factory OnlineArenaDto.fromJson(Map<String, Object?> json) => OnlineArenaDto(
    run: switch (json['run']) {
      null => null,
      final run => OnlineArenaRunDto.fromJson(
        Map<String, Object?>.from(run as Map),
      ),
    },
    best: json['best'] as int?,
    isLost: json['isLost']! as bool,
    waitedMs: json['waitedMs'] as int?,
    matchId: json['matchId'] as String?,
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'run': ?run?.toJson(),
    'best': ?best,
    'isLost': isLost,
    'waitedMs': ?waitedMs,
    'matchId': ?matchId,
  };

  /// After this long, the wins of two opponents may differ by one, after twice as
  /// long by two, and so on. So everybody finds somebody, if anybody waits.
  static const waitPerWin = Duration(seconds: 30);

  /// How often the app asks again with [findArenaOpponent] while the player
  /// waits.
  static const askInterval = Duration(seconds: 4);
}

/// One step of the player in a run. It counts only for the run and the offer
/// that they saw, so it can be sent again.
@immutable
class const ArenaStepRequest({
  required final String runId,

  /// The [ArenaRun.steps] of the run that the player saw.
  required final int seen,
  required final ArenaStep step,
}) {
  /// Decodes an [ArenaStepRequest] from JSON.
  factory ArenaStepRequest.fromJson(Map<String, Object?> json) =>
      ArenaStepRequest(
        runId: json['runId']! as String,
        seen: json['seen']! as int,
        step: ArenaStep.fromJson(
          Map<String, Object?>.from(json['step']! as Map),
        ),
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'runId': runId,
    'seen': seen,
    'step': step.toJson(),
  };
}

/// The online arena of the signed-in player.
const getOnlineArena = Endpoint<EmptyPayload, OnlineArenaDto>.get(
  '/api/v1/arena',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OnlineArenaDto.fromJson,
  encodeResponse: _encodeArena,
);

/// Begins a run. One that is not over goes on instead.
const startOnlineArena = Endpoint<EmptyPayload, OnlineArenaDto>.post(
  '/api/v1/arena/start',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OnlineArenaDto.fromJson,
  encodeResponse: _encodeArena,
);

/// Takes a step in the run. One that is not possible any more changes nothing.
const takeArenaStep = Endpoint<ArenaStepRequest, OnlineArenaDto>.post(
  '/api/v1/arena/step',
  decodeRequest: ArenaStepRequest.fromJson,
  encodeRequest: _encodeStep,
  decodeResponse: OnlineArenaDto.fromJson,
  encodeResponse: _encodeArena,
);

/// Looks for an opponent who has won as often. The app sends it again every
/// [OnlineArenaDto.askInterval] while the player waits: the longer that takes,
/// the more the wins may differ, and whoever stops asking is not matched.
const findArenaOpponent = Endpoint<EmptyPayload, OnlineArenaDto>.post(
  '/api/v1/arena/find',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OnlineArenaDto.fromJson,
  encodeResponse: _encodeArena,
);

/// Stops looking for an opponent. A match that was found already goes on.
const stopFindingArenaOpponent = Endpoint<EmptyPayload, OnlineArenaDto>.post(
  '/api/v1/arena/stop',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: OnlineArenaDto.fromJson,
  encodeResponse: _encodeArena,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeStep(ArenaStepRequest v) => v.toJson();
Map<String, Object?> _encodeArena(OnlineArenaDto v) => v.toJson();
