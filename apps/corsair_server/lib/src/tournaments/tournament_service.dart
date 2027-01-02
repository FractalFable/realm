import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;
import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart' show TxSession;
import 'package:realm_protocol/realm_protocol.dart';

import '../decks/deck_service.dart';
import '../matches/match_repository.dart';
import '../matches/match_service.dart';
import '../profiles/profile_service.dart';
import 'tournament_repository.dart';

/// Runs tournaments between the players of this server by [TournamentRules].
///
/// The end of a match does not touch the tournament. [settleAll] finds it over
/// and counts it, in the transaction that forgets the match, so it counts once,
/// also if the server stops in between.
class TournamentService(
  final TournamentRepository _repository,
  final MatchService _matches,
  final DeckService _decks,
  final ProfileService _profiles, {

  /// Lets a player lose the match that goes on, so that the table hears of it.
  required final Future<void> Function(String matchId, String accountId)
  _giveUp,

  /// Ends matches whose time is over.
  required final Future<void> Function() _enforceTime,
  final DateTime Function() clock = DateTime.now,
  final void Function()? onChanged,
  final void Function()? onMatchStarted,
}) {
  /// How long a tournament waits for its start.
  static const maxSignUp = Duration(days: 7);

  final Random _random = Random.secure();
  Timer? _timer;

  /// Until [open], nobody is late: they could not get ready.
  bool _isOpen = false;
  Future<void> _work = Future.value();

  /// Goes on with the tournaments from before, and from then on looks every few
  /// seconds whether somebody is late.
  Future<void> open({Duration interval = const Duration(seconds: 3)}) async {
    for (final id in await _repository.listRunning()) {
      await _repository.runTx((tx) async {
        await MatchRepository.lockStarts(tx);
        final row = await _repository.load(tx, id);
        if (row case TournamentRow(status: .running, :final tournament?)) {
          // Nobody could get ready while the server was away.
          await _repository.save(
            tx,
            row.copyWith(
              tournament: TournamentRules.waitAnew(tournament, clock()),
            ),
            now: clock(),
          );
        }
      });
    }
    _isOpen = true;
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => unawaited(tick()));
  }

  /// Stops looking.
  Future<void> close() async {
    _timer?.cancel();
    await _work;
    _isOpen = false;
  }

  /// Does what is due by now.
  Future<void> tick() => _inTurn([_cancelOld, _enforceTime, _settleAll]);

  Future<void> _cancelOld() async {
    final cancelled = await _repository.cancelOlderThan(
      clock().toUtc().subtract(maxSignUp),
    );
    if (cancelled > 0) {
      onChanged?.call();
    }
  }

  /// Counts the matches that are over, and begins what comes next.
  Future<void> settleAll() => _inTurn([_settleAll]);

  Future<void> _inTurn(List<Future<void> Function()> actions) =>
      _work = _work.then((_) async {
        for (final action in actions) {
          if (_isOpen) {
            await _try(action);
          }
        }
      });

  /// A failure waits for the next time, and stops nothing else.
  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      stderr.writeln('tournaments: ${e.runtimeType}');
    }
  }

  Future<void> _settleAll() async {
    for (final id in await _repository.listRunning()) {
      await _try(() => _change(id, (_, row) async => Ok(row)));
    }
    await _endLost();
  }

  /// Ends the matches of players who are out of their tournament, so that their
  /// opponents can go on.
  Future<void> _endLost() async {
    for (final (:matchId, :accountId) in await _repository.listLost()) {
      await _try(() => _giveUp(matchId, accountId));
    }
  }

  /// Lists the tournaments for [accountId].
  Future<TournamentsResponse> list(String accountId) async {
    final rows = await _repository.list();
    final names = await _namesOf(rows);
    final mine = rows.where((row) => row.isPlayedBy(accountId)).firstOrNull;
    return TournamentsResponse(
      tournaments: [
        for (final row in rows)
          TournamentSummaryDto(
            id: row.id,
            name: row.name,
            status: row.status,
            hostHandle: names[row.hostAccountId] ?? 'Host',
            playerCount: row.players.length,
            isMine: row.isPlayedBy(accountId),
            winnerHandle: switch (row) {
              TournamentRow(status: .finished, :final tournament?) =>
                names[row
                    .players[TournamentRules.ranking(tournament).first]
                    ?.accountId],
              _ => null,
            },
            formatId: row.formatId,
          ),
      ],
      mine: mine == null ? null : _dtoOf(mine, accountId, names),
    );
  }

  /// The tournament with [id], for [accountId].
  Future<ApiResult<TournamentDto>> get(String accountId, String id) async {
    final row = await _repository.runTx((tx) => _repository.load(tx, id));
    return row == null
        ? Err(_notFound)
        : Ok(_dtoOf(row, accountId, await _namesOf([row])));
  }

  /// Opens a tournament of [accountId] for sign-up.
  Future<ApiResult<TournamentDto>> create({
    required String accountId,
    required String email,
    required CreateTournamentRequest request,
  }) async {
    if (checkTournamentName(request.name) case final problem?) {
      return Err(
        ApiError(
          code: .validationFailed,
          message: problem,
          fieldErrors: const {'name': 'invalid'},
        ),
      );
    }
    final String? formatId;
    switch (_decks.formatFor(request.formatId)) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        formatId = value;
    }
    await _profiles.getOrCreateProfile(accountId: accountId, email: email);
    DeckList? deck;
    if (request.deckId case final deckId?) {
      switch (await _decks.loadValidOwnedDeck(
        accountId,
        deckId,
        formatId: formatId,
      )) {
        case Err(:final error):
          return Err(error);
        case Ok(:final value):
          deck = value;
      }
    }
    final created = await _repository.runTx<ApiResult<String>>((tx) async {
      await MatchRepository.lockStarts(tx);
      if (await MatchRepository.whyRemoved(tx, [accountId]) case final error?) {
        return Err(error);
      }
      final open = await _repository.listOpen(tx);
      if (open.where((row) => row.hostAccountId == accountId).firstOrNull
          case final row?) {
        return Err(
          _conflict('You already host “${row.name}”. Finish it first.'),
        );
      }
      if (deck != null) {
        if (_whyBusy(open, accountId) case final error?) {
          return Err(error);
        }
      }
      final id = await _repository.insert(
        tx,
        name: request.name.trim(),
        hostAccountId: accountId,
        bracketSize: request.bracketSize,
        formatId: formatId,
        now: clock(),
      );
      if (deck != null) {
        await _repository.putPlayer(tx, id, accountId, deck);
      }
      return Ok(id);
    });
    switch (created) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        onChanged?.call();
        return await get(accountId, value);
    }
  }

  /// Does [act] for [accountId] in the tournament with [id].
  Future<ApiResult<TournamentDto>> act({
    required String accountId,
    required String email,
    required String id,
    required TournamentAct act,
  }) async {
    final withoutDeck = <String>[];
    final result = await switch (act) {
      JoinTournament(:final deckId) => _join(id, accountId, email, deckId),
      LeaveTournament() => _remove(id, (row) => row.numberOf(accountId)),
      RemoveTournamentPlayer(:final player) => _remove(
        id,
        (_) => player,
        hostId: accountId,
      ),
      StartTournament() => _change(
        id,
        hostId: accountId,
        (tx, row) => _start(tx, row, withoutDeck),
      ),
      CancelTournament() => _change(
        id,
        hostId: accountId,
        (_, row) async =>
            Ok(row.status.isOpen ? row.copyWith(status: .cancelled) : row),
      ),
      final ReadyForGame act => _change(
        id,
        (tx, row) => _setReady(tx, row, accountId, act),
      ),
    };
    if (act is LeaveTournament || act is RemoveTournamentPlayer) {
      await _try(_endLost);
    }
    return switch (result) {
      Err() when withoutDeck.isNotEmpty => Err(await _needsDecks(withoutDeck)),
      Err(:final error) => Err(error),
      Ok(:final value) => Ok(_dtoOf(value, accountId, await _namesOf([value]))),
    };
  }

  static ApiError get _notFound =>
      ApiError(code: .notFound, message: 'Tournament not found.');

  static ApiError _conflict(String message) =>
      ApiError(code: .conflict, message: message);

  ApiError? _whyBusy(List<TournamentRow> open, String accountId) =>
      switch (open.where((row) => row.isPlayedBy(accountId)).firstOrNull) {
        null => null,
        final row => _conflict(
          'You already play in “${row.name}”. Leave it first.',
        ),
      };

  Future<ApiResult<TournamentRow>> _join(
    String id,
    String accountId,
    String email,
    String deckId,
  ) async {
    await _profiles.getOrCreateProfile(accountId: accountId, email: email);
    switch (await _decks.loadValidOwnedDeck(accountId, deckId)) {
      case Err(:final error):
        return Err(error);
      case Ok(value: final deck):
        return await _change(id, (tx, row) async {
          if (row.status != .signUp) {
            return Err(_conflict('Nobody can sign up any more.'));
          }
          if (_decks.refuse(deck, formatId: row.formatId) case final error?) {
            return Err(error);
          }
          if (await MatchRepository.whyRemoved(tx, [accountId])
              case final error?) {
            return Err(error);
          }
          if (row.numberOf(accountId) == null) {
            if (_whyBusy(await _repository.listOpen(tx), accountId)
                case final error?) {
              return Err(error);
            }
            if (row.players.length >= TournamentRules.maxPlayers) {
              return Err(_conflict('The tournament is full.'));
            }
          }
          await _repository.putPlayer(tx, id, accountId, deck);
          return Ok((await _repository.load(tx, id))!);
        });
    }
  }

  Future<ApiResult<TournamentRow>> _start(
    TxSession tx,
    TournamentRow row,

    /// Gets the accounts whose decks are no longer legal.
    List<String> withoutDeck,
  ) async {
    if (row.status == .running) {
      return Ok(row); // The answer to the first time got lost.
    }
    if (row.status != .signUp) {
      return Err(_conflict('The tournament is over.'));
    }
    final numbers = <int>[];
    for (final MapEntry(key: number, value: player) in row.players.entries) {
      if (await MatchRepository.whyRemoved(tx, [player.accountId]) != null) {
        await _repository.removePlayer(tx, row.id, number);
        continue;
      }
      numbers.add(number);
      if (!_decks.isLegal(player.deck, formatId: row.formatId)) {
        withoutDeck.add(player.accountId);
      }
    }
    if (numbers.length < TournamentRules.minPlayers) {
      withoutDeck.clear();
      return Err(_conflict('At least two players have to sign up.'));
    }
    if (withoutDeck.isNotEmpty) {
      return Err(_conflict('Some decks are no longer allowed.'));
    }
    return Ok(
      (await _repository.load(tx, row.id))!.copyWith(
        status: .running,
        tournament: TournamentRules.start(
          numbers,
          bracketSize: row.bracketSize,
          random: _random,
          now: clock(),
        ),
      ),
    );
  }

  /// Asked for after the transaction, which would wait for another connection.
  Future<ApiError> _needsDecks(List<String> accountIds) async {
    final names = await _profiles.findHandles(accountIds);
    return _conflict(
      'The rules for decks have changed. A new deck is needed from: '
      '${[for (final id in accountIds) names[id] ?? 'a player'].join(', ')}.',
    );
  }

  Future<ApiResult<TournamentRow>> _setReady(
    TxSession tx,
    TournamentRow row,
    String accountId,
    ReadyForGame act,
  ) async {
    final number = row.numberOf(accountId);
    final tournament = row.tournament;
    if (number == null || tournament == null || row.status != .running) {
      return Err(_conflict('You do not play in this tournament now.'));
    }
    final next = TournamentRules.setReady(
      tournament,
      number,
      round: act.round,
      game: act.game,
      now: clock(),
      isReady: act.isReady,
    );
    if (act.isReady &&
        !identical(next, tournament) &&
        await MatchRepository.arePlaying(tx, [accountId])) {
      return Err(_conflict('Finish your other match first.'));
    }
    return Ok(row.copyWith(tournament: next));
  }

  /// Takes out the player whom [whom] names, for the host if there is a
  /// [hostId].
  Future<ApiResult<TournamentRow>> _remove(
    String id,
    int? Function(TournamentRow row) whom, {
    String? hostId,
  }) => _change(id, hostId: hostId, (tx, row) async {
    final number = whom(row);
    if (number == null || !row.players.containsKey(number)) {
      return Ok(row);
    }
    switch (row.status) {
      case .signUp:
        await _repository.removePlayer(tx, id, number);
        return Ok((await _repository.load(tx, id))!);
      case .running:
        // [_endLost] ends their game, if there is one.
        return Ok(
          row.copyWith(
            tournament: TournamentRules.drop(row.tournament!, number),
          ),
        );
      case .finished || .cancelled:
        return Ok(row);
    }
  });

  static ApiError get _onlyHost =>
      ApiError(code: .forbidden, message: 'Only the host can do that.');

  /// Counts what has happened in the tournament with [id], lets [action] change
  /// it, and begins what comes next.
  Future<ApiResult<TournamentRow>> _change(
    String id,
    Future<ApiResult<TournamentRow>> Function(TxSession tx, TournamentRow row)
    action, {
    String? hostId,
  }) async {
    final started = <String>[];
    var hasChanged = false;
    final result = await _repository.runTx<ApiResult<TournamentRow>>((
      tx,
    ) async {
      await MatchRepository.lockStarts(tx);
      final before = await _repository.load(tx, id);
      if (before == null) {
        return Err(_notFound);
      }
      if (hostId != null && before.hostAccountId != hostId) {
        return Err(_onlyHost);
      }
      final TournamentRow acted;
      switch (await action(tx, await _countResults(tx, before))) {
        case Err(:final error):
          return Err(error);
        case Ok(:final value):
          acted = value;
      }
      final after = await _goOn(tx, acted, started);
      hasChanged =
          after.players.length != before.players.length ||
          _textOf(after) != _textOf(before) ||
          !_haveSameDecks(after, before);
      if (hasChanged) {
        await _repository.save(tx, after, now: clock());
      }
      return Ok(after);
    });
    for (final matchId in started) {
      await _matches.loadMatch(matchId);
    }
    if (started.isNotEmpty) {
      onMatchStarted?.call();
    }
    if (hasChanged) {
      onChanged?.call();
    }
    return result;
  }

  static String _textOf(TournamentRow row) =>
      jsonEncode([row.status.name, row.tournament?.toJson()]);

  static bool _haveSameDecks(TournamentRow a, TournamentRow b) => a
      .players
      .entries
      .every((entry) => entry.value.deck == b.players[entry.key]?.deck);

  /// Counts the matches that are over.
  Future<TournamentRow> _countResults(TxSession tx, TournamentRow row) async {
    var tournament = row.tournament;
    if (tournament == null || row.status != .running) {
      return row;
    }
    for (final pairing in tournament.rounds.last.pairings) {
      final matchId = pairing.matchId;
      if (pairing.isOver || matchId == null) {
        continue;
      }
      final (:isOver, :winner) = await _repository.matchEnd(tx, matchId);
      if (isOver) {
        tournament = TournamentRules.finishGame(
          tournament!,
          matchId,
          winner: winner == null ? null : row.numberOf(winner),
          now: clock(),
        );
      }
    }
    return row.copyWith(tournament: tournament);
  }

  /// Takes out who can no longer play, begins the next round if this one is
  /// over, and starts the games for which both are ready.
  Future<TournamentRow> _goOn(
    TxSession tx,
    TournamentRow row,
    List<String> started,
  ) async {
    var tournament = row.tournament;
    if (tournament == null || row.status != .running) {
      return row;
    }
    final active = tournament.players.where((player) => !player.isOut);
    final wasRemoved =
        await MatchRepository.whyRemoved(tx, [
          for (final player in active) ?row.players[player.number]?.accountId,
        ]) !=
        null;
    for (final player in active) {
      final entry = row.players[player.number];
      // Only the cards count here. A deck that fitted the format at the start
      // stays until the end, also over the day of a rotation.
      if (entry == null ||
          !_decks.isLegal(entry.deck) ||
          (wasRemoved &&
              await MatchRepository.whyRemoved(tx, [entry.accountId]) !=
                  null)) {
        tournament = TournamentRules.drop(tournament!, player.number);
      }
    }
    tournament = TournamentRules.passTime(tournament!, clock());
    for (final pairing in tournament.rounds.last.pairings) {
      final second = pairing.second;
      if (pairing.isOver ||
          second == null ||
          pairing.matchId != null ||
          pairing.ready.length < 2) {
        continue;
      }
      final isFree = <int, bool>{
        for (final number in [pairing.first, second])
          number: !await MatchRepository.arePlaying(tx, [
            row.players[number]!.accountId,
          ]),
      };
      if (isFree.containsValue(false)) {
        // They began something else after they were ready.
        for (final MapEntry(key: number, value: isFree) in isFree.entries) {
          if (!isFree) {
            tournament = TournamentRules.setReady(
              tournament!,
              number,
              round: tournament.rounds.length - 1,
              game: pairing.game,
              now: clock(),
              isReady: false,
            );
          }
        }
        continue;
      }
      final (first, other) = (
        row.players[pairing.first]!,
        row.players[second]!,
      );
      final match = await _matches.insertValidatedMatch(
        tx,
        mode: 'tournament',
        p1AccountId: first.accountId,
        p2AccountId: other.accountId,
        p1Deck: first.deck,
        p2Deck: other.deck,
        allowSpectators: true,
        allowCoach: false,
        turnOrderChooser: switch (TournamentRules.turnOrderChooser(
          tournament!,
          pairing,
        )) {
          null => null,
          final number => number == pairing.first ? .p1 : .p2,
        },
        limit: TournamentRules.gameTime,
        tournamentId: row.id,
      );
      switch (match) {
        case Err(:final error):
          throw StateError(error.message);
        case Ok(:final value):
          started.add(value.id);
          tournament = TournamentRules.startGame(tournament, pairing, value.id);
      }
    }
    tournament = TournamentRules.advance(
      tournament!,
      random: _random,
      now: clock(),
    );
    return row.copyWith(
      tournament: tournament,
      status: tournament.isOver ? .finished : null,
    );
  }

  Future<Map<String, String>> _namesOf(List<TournamentRow> rows) =>
      _profiles.findHandles({
        for (final row in rows) ...[
          row.hostAccountId,
          for (final player in row.players.values) player.accountId,
        ],
      });

  TournamentDto _dtoOf(
    TournamentRow row,
    String accountId,
    Map<String, String> names,
  ) {
    final me = row.numberOf(accountId);
    return TournamentDto(
      id: row.id,
      name: row.name,
      status: row.status,
      hostHandle: names[row.hostAccountId] ?? 'Host',
      isHost: row.hostAccountId == accountId,
      players: {
        for (final MapEntry(:key, :value) in row.players.entries)
          key: names[value.accountId] ?? 'Player $key',
      },
      now: clock().toUtc(),
      bracketSize: row.bracketSize,
      me: me,
      deckName: row.players[me]?.deck.name,
      tournament: row.tournament,
      formatId: row.formatId,
    );
  }
}
