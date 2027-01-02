import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// How far a tournament is.
enum TournamentStatus {
  /// Players can sign up, and the host has not started it.
  signUp,
  running,
  finished,
  cancelled;

  /// Parses a [TournamentStatus] from its wire [name].
  static TournamentStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'status', 'Unknown TournamentStatus.'));

  /// Whether it still goes on, or will.
  bool get isOpen => this == .signUp || this == .running;
}

/// What is wrong with [name] for a tournament, or `null`.
String? checkTournamentName(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty
      ? 'Give the tournament a name.'
      : trimmed.length > 60 || trimmed.contains('\n')
      ? 'The name can have one line of up to 60 characters.'
      : null;
}

/// A tournament in the list.
@immutable
class const TournamentSummaryDto({
  required final String id,
  required final String name,
  required final TournamentStatus status,
  required final String hostHandle,
  required final int playerCount,

  /// Whether whoever asks has signed up for it, and has not left.
  required final bool isMine,

  /// Who won, once it is finished.
  final String? winnerHandle,

  /// As in [TournamentDto.formatId].
  final String? formatId,
}) {
  /// Decodes a [TournamentSummaryDto] from JSON.
  factory TournamentSummaryDto.fromJson(Map<String, Object?> json) =>
      TournamentSummaryDto(
        id: json['id']! as String,
        name: json['name']! as String,
        status: TournamentStatus.fromName(json['status']! as String),
        hostHandle: json['hostHandle']! as String,
        playerCount: json['playerCount']! as int,
        isMine: json['isMine']! as bool,
        winnerHandle: json['winnerHandle'] as String?,
        formatId: json['formatId'] as String?,
      );

  /// Encodes this summary to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'status': status.name,
    'hostHandle': hostHandle,
    'playerCount': playerCount,
    'isMine': isMine,
    'winnerHandle': ?winnerHandle,
    'formatId': ?formatId,
  };
}

/// All about one tournament, for whoever asks. Nobody is told what others play.
@immutable
class TournamentDto {
  /// Creates a [TournamentDto].
  TournamentDto({
    required this.id,
    required this.name,
    required this.status,
    required this.hostHandle,
    required this.isHost,
    required Map<int, String> players,
    required this.now,
    this.bracketSize,
    this.me,
    this.deckName,
    this.tournament,
    this.formatId,
  }) : players = Map.unmodifiable(players);

  /// Decodes a [TournamentDto] from JSON.
  factory TournamentDto.fromJson(Map<String, Object?> json) => TournamentDto(
    id: json['id']! as String,
    name: json['name']! as String,
    status: TournamentStatus.fromName(json['status']! as String),
    hostHandle: json['hostHandle']! as String,
    isHost: json['isHost']! as bool,
    players: {
      for (final MapEntry(:key, :value) in (json['players']! as Map).entries)
        int.parse(key as String): value as String,
    },
    now: DateTime.parse(json['now']! as String).toUtc(),
    bracketSize: json['bracketSize'] as int?,
    me: json['me'] as int?,
    deckName: json['deckName'] as String?,
    tournament: switch (json['tournament']) {
      final Map<Object?, Object?> tournament => Tournament.fromJson(
        Map<String, Object?>.from(tournament),
      ),
      _ => null,
    },
    formatId: json['formatId'] as String?,
  );

  final String id;
  final String name;
  final TournamentStatus status;
  final String hostHandle;

  /// Whether whoever asks is the host.
  final bool isHost;

  /// The names of the players by their number, in the order of sign-up.
  final Map<int, String> players;

  /// The time on the server, because the clocks of devices differ. The times in
  /// [tournament] go by it.
  final DateTime now;

  /// The bracket that the host chose, or `null` for the usual one.
  final int? bracketSize;

  /// The number of whoever asks, if they have signed up.
  final int? me;

  /// The deck that they play.
  final String? deckName;

  /// Its rounds, once it has started.
  final Tournament? tournament;

  /// The ID of the format that all decks have to fit when it starts, or `null`
  /// if every deck is allowed or the server does not say.
  final String? formatId;

  /// The name of the player with [number].
  String nameOf(int number) => players[number] ?? 'Player $number';

  /// Whether whoever asks still plays, or will.
  bool get isPlaying => switch ((status, me, tournament)) {
    (.signUp, _?, _) => true,
    (.running, final me?, final tournament?) => !tournament.player(me).isOut,
    _ => false,
  };

  /// The pairing of whoever asks in the current round, unless it is over.
  TournamentPairing? get myPairing => switch ((status, me, tournament)) {
    (.running, final me?, final tournament?) => switch (tournament.pairingOf(
      me,
    )) {
      final pairing? when !pairing.isOver => pairing,
      _ => null,
    },
    _ => null,
  };

  /// Encodes this tournament to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'status': status.name,
    'hostHandle': hostHandle,
    'isHost': isHost,
    'players': {
      for (final MapEntry(:key, :value) in players.entries) '$key': value,
    },
    'now': now.toUtc().toIso8601String(),
    'bracketSize': ?bracketSize,
    'me': ?me,
    'deckName': ?deckName,
    'tournament': ?tournament?.toJson(),
    'formatId': ?formatId,
  };
}

/// The tournaments on this server.
@immutable
class TournamentsResponse {
  /// Creates a [TournamentsResponse].
  TournamentsResponse({
    required List<TournamentSummaryDto> tournaments,
    this.mine,
  }) : tournaments = List.unmodifiable(tournaments);

  /// Decodes a [TournamentsResponse] from JSON.
  factory TournamentsResponse.fromJson(Map<String, Object?> json) =>
      TournamentsResponse(
        tournaments: [
          for (final raw in json['tournaments']! as List<Object?>)
            TournamentSummaryDto.fromJson(
              Map<String, Object?>.from(raw! as Map),
            ),
        ],
        mine: switch (json['mine']) {
          final Map<Object?, Object?> mine => TournamentDto.fromJson(
            Map<String, Object?>.from(mine),
          ),
          _ => null,
        },
      );

  /// Those that go on, and then the last ones that are finished.
  final List<TournamentSummaryDto> tournaments;

  /// The one in which whoever asks plays, or will. Nobody is in two at once.
  final TournamentDto? mine;

  /// Encodes this response to JSON.
  Map<String, Object?> toJson() => {
    'tournaments': [for (final entry in tournaments) entry.toJson()],
    'mine': ?mine?.toJson(),
  };
}

/// Opens a tournament for sign-up.
@immutable
class const CreateTournamentRequest({
  required final String name,

  /// How many play the bracket, 0 for none, or `null` for the usual number.
  final int? bracketSize,

  /// The deck of the host, or `null` if they do not play.
  final String? deckId,

  /// The ID of the format that all decks have to fit, or `null` for the usual
  /// one, which is also what apps get that do not know of formats.
  final String? formatId,
}) {
  /// Decodes a [CreateTournamentRequest] from JSON.
  factory CreateTournamentRequest.fromJson(Map<String, Object?> json) {
    final bracketSize = json['bracketSize'] as int?;
    if (bracketSize != null &&
        bracketSize != 0 &&
        !TournamentRules.bracketSizes.contains(bracketSize)) {
      throw ArgumentError.value(bracketSize, 'bracketSize', 'No such bracket.');
    }
    return CreateTournamentRequest(
      name: json['name']! as String,
      bracketSize: bracketSize,
      deckId: json['deckId'] as String?,
      formatId: json['formatId'] as String?,
    );
  }

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'bracketSize': ?bracketSize,
    'deckId': ?deckId,
    'formatId': ?formatId,
  };
}

/// Asks for one tournament.
@immutable
class const GetTournamentRequest({required final String id}) {
  /// Decodes a [GetTournamentRequest] from JSON.
  factory GetTournamentRequest.fromJson(Map<String, Object?> json) =>
      GetTournamentRequest(id: json['id']! as String);

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

/// Something that a player or the host does in a tournament. Each can be sent
/// again without doing more.
@immutable
sealed class TournamentAct {
  const TournamentAct();

  /// Decodes a [TournamentAct] from JSON.
  factory TournamentAct.fromJson(Map<String, Object?> json) =>
      switch (json['kind']) {
        'join' => JoinTournament(deckId: json['deckId']! as String),
        'leave' => const LeaveTournament(),
        'start' => const StartTournament(),
        'cancel' => const CancelTournament(),
        'remove' => RemoveTournamentPlayer(json['player']! as int),
        'ready' => ReadyForGame(
          round: json['round']! as int,
          game: json['game']! as int,
          isReady: json['isReady']! as bool,
        ),
        final other => throw ArgumentError.value(
          other,
          'kind',
          'Unknown TournamentAct.',
        ),
      };

  /// Encodes this to JSON.
  Map<String, Object?> toJson();
}

/// Signs up with a deck, or takes another deck before the start.
final class const JoinTournament({required final String deckId})
    extends TournamentAct {
  @override
  Map<String, Object?> toJson() => {'kind': 'join', 'deckId': deckId};
}

/// Takes the player out. If they are in a game, they lose it.
final class const LeaveTournament() extends TournamentAct {
  @override
  Map<String, Object?> toJson() => {'kind': 'leave'};
}

/// Lets the host begin the first round.
final class const StartTournament() extends TournamentAct {
  @override
  Map<String, Object?> toJson() => {'kind': 'start'};
}

/// Lets the host end the tournament without a winner.
final class const CancelTournament() extends TournamentAct {
  @override
  Map<String, Object?> toJson() => {'kind': 'cancel'};
}

/// Lets the host take out the player with this number.
final class const RemoveTournamentPlayer(final int player)
    extends TournamentAct {
  @override
  Map<String, Object?> toJson() => {'kind': 'remove', 'player': player};
}

/// Says whether the player is ready for a game. It counts only for the round
/// (its index) and the game that they saw.
final class const ReadyForGame({
  required final int round,
  required final int game,
  final bool isReady = true,
}) extends TournamentAct {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'ready',
    'round': round,
    'game': game,
    'isReady': isReady,
  };
}

/// Does [act] in the tournament with [id].
@immutable
class const TournamentActRequest({
  required final String id,
  required final TournamentAct act,
}) {
  /// Decodes a [TournamentActRequest] from JSON.
  factory TournamentActRequest.fromJson(Map<String, Object?> json) =>
      TournamentActRequest(
        id: json['id']! as String,
        act: TournamentAct.fromJson(
          Map<String, Object?>.from(json['act']! as Map),
        ),
      );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'id': id, 'act': act.toJson()};
}

/// Lists the tournaments, with all about the one of whoever asks.
const listTournaments = Endpoint<EmptyPayload, TournamentsResponse>.get(
  '/api/v1/tournaments',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: TournamentsResponse.fromJson,
  encodeResponse: _encodeList,
);

/// Opens a tournament.
const createTournament = Endpoint<CreateTournamentRequest, TournamentDto>.post(
  '/api/v1/tournaments',
  decodeRequest: CreateTournamentRequest.fromJson,
  encodeRequest: _encodeCreate,
  decodeResponse: TournamentDto.fromJson,
  encodeResponse: _encodeTournament,
);

/// Fetches one tournament.
const getTournament = Endpoint<GetTournamentRequest, TournamentDto>.post(
  '/api/v1/tournaments/get',
  decodeRequest: GetTournamentRequest.fromJson,
  encodeRequest: _encodeGet,
  decodeResponse: TournamentDto.fromJson,
  encodeResponse: _encodeTournament,
);

/// Does something in a tournament.
const actInTournament = Endpoint<TournamentActRequest, TournamentDto>.post(
  '/api/v1/tournaments/act',
  decodeRequest: TournamentActRequest.fromJson,
  encodeRequest: _encodeAct,
  decodeResponse: TournamentDto.fromJson,
  encodeResponse: _encodeTournament,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeList(TournamentsResponse v) => v.toJson();
Map<String, Object?> _encodeCreate(CreateTournamentRequest v) => v.toJson();
Map<String, Object?> _encodeGet(GetTournamentRequest v) => v.toJson();
Map<String, Object?> _encodeAct(TournamentActRequest v) => v.toJson();
Map<String, Object?> _encodeTournament(TournamentDto v) => v.toJson();
