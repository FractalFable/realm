import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Where the tournaments are.
abstract interface class TournamentRepository {
  /// Whether there is an account that can play in one.
  bool get isSignedIn;

  /// Whether nobody is signed in only because the server did not answer.
  bool get isServerGone;

  /// Says that some tournament is different now, or may be, as after the
  /// connection came back.
  Stream<void> get changes;

  /// The tournaments, with all about the player's own.
  Future<ApiResult<TournamentsResponse>> list();

  /// The tournament with [id].
  Future<ApiResult<TournamentDto>> get(String id);

  /// Opens a tournament for sign-up.
  Future<ApiResult<TournamentDto>> create(CreateTournamentRequest request);

  /// Does [act] in the tournament with [id].
  Future<ApiResult<TournamentDto>> act(String id, TournamentAct act);
}

/// Asks the Corsair server.
final class ApiTournamentRepository implements TournamentRepository {
  /// Creates one that calls these functions each time.
  const ApiTournamentRepository(
    this._api, {
    required this._isSignedIn,
    required this._isServerGone,
    required this._changes,
  });

  final ApiClient _api;
  final bool Function() _isSignedIn;
  final bool Function() _isServerGone;
  final Stream<void> Function() _changes;

  @override
  bool get isSignedIn => _isSignedIn();

  @override
  bool get isServerGone => _isServerGone();

  @override
  Stream<void> get changes => _changes();

  @override
  Future<ApiResult<TournamentsResponse>> list() =>
      _api.call(listTournaments, const EmptyPayload());

  @override
  Future<ApiResult<TournamentDto>> get(String id) =>
      _api.call(getTournament, GetTournamentRequest(id: id));

  @override
  Future<ApiResult<TournamentDto>> create(CreateTournamentRequest request) =>
      _api.call(createTournament, request);

  @override
  Future<ApiResult<TournamentDto>> act(String id, TournamentAct act) =>
      _api.call(actInTournament, TournamentActRequest(id: id, act: act));
}

/// Knows only [tournaments]. For tests, previews, and an app without a server.
class FakeTournamentRepository implements TournamentRepository {
  /// Creates one in which nobody [isSignedIn], unless it says so.
  FakeTournamentRepository({
    this.isSignedIn = false,
    this.tournaments = const [],
    this.onAct,
  });

  @override
  bool isSignedIn;

  @override
  bool isServerGone = false;

  /// All about each.
  List<TournamentDto> tournaments;

  /// Answers to what the player does, with the request or the act.
  Future<ApiResult<TournamentDto>> Function(String? id, Object request)? onAct;

  /// Stops [list] and [get] with this error.
  ApiError? error;

  /// What was asked for so far, such as `list`.
  final List<String> calls = [];

  @override
  Stream<void> changes = const Stream.empty();

  @override
  Future<ApiResult<TournamentsResponse>> list() async {
    calls.add('list');
    if (error case final error?) {
      return Err(error);
    }
    return Ok(
      TournamentsResponse(
        tournaments: [
          for (final entry in tournaments)
            TournamentSummaryDto(
              id: entry.id,
              name: entry.name,
              status: entry.status,
              hostHandle: entry.hostHandle,
              playerCount: entry.players.length,
              isMine: entry.isPlaying,
            ),
        ],
        mine: tournaments
            .where((entry) => entry.isPlaying && entry.status.isOpen)
            .firstOrNull,
      ),
    );
  }

  @override
  Future<ApiResult<TournamentDto>> get(String id) async {
    calls.add('get $id');
    if (error case final error?) {
      return Err(error);
    }
    final found = tournaments.where((entry) => entry.id == id).firstOrNull;
    return found == null
        ? Err(ApiError(code: .notFound, message: 'Tournament not found.'))
        : Ok(found);
  }

  @override
  Future<ApiResult<TournamentDto>> create(CreateTournamentRequest request) =>
      _act(null, request);

  @override
  Future<ApiResult<TournamentDto>> act(String id, TournamentAct act) =>
      _act(id, act);

  Future<ApiResult<TournamentDto>> _act(String? id, Object request) async {
    calls.add('${request.runtimeType}');
    return await onAct?.call(id, request) ??
        Err(ApiError(code: .serviceUnavailable, message: 'Nobody answers.'));
  }
}
