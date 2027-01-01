import 'dart:math';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart' show TxSession;
import 'package:realm_protocol/realm_protocol.dart';

import '../matches/match_repository.dart';
import '../matches/match_service.dart';
import 'arena_repository.dart';

/// The online arena: the rules of [ArenaEngine], but the run is kept here, and
/// the opponents are people who have won about as often.
///
/// The end of a match does not touch the run. Whoever looks at the run next
/// finds the match over and counts it, in the same transaction that forgets the
/// match, so it counts once, also if the server stops in between.
class ArenaService(
  final ArenaRepository _repository,
  final MatchService _matches,
  final CardCatalog _catalog, {
  final DateTime Function() clock = DateTime.now,
  final void Function()? onMatchStarted,
}) {
  /// Who has not asked for so long has closed the app. Browsers let a page that
  /// is not in sight ask only once a minute.
  static const patience = Duration(seconds: 90);

  late final ArenaEngine _engine = ArenaEngine(_catalog);
  final Random _random = Random.secure();

  ArenaRun _newRun() => ArenaRun(seed: _random.nextInt(0x7FFFFFFF));

  /// [run] with another seed. Each offer gets a seed of its own, because players
  /// who have seen a few offers could try all seeds and find the one that gives
  /// them, and then they would know all that comes.
  ArenaRun _reseeded(ArenaRun run) =>
      ArenaRun.fromJson({...run.toJson(), 'seed': _newRun().seed});

  /// What [accountId] sees of the arena.
  Future<OnlineArenaDto> get(String accountId) =>
      _repository.runTx((tx) async => _dtoOf(await _load(tx, accountId)));

  /// Begins a run for [accountId], unless one goes on.
  Future<ApiResult<OnlineArenaDto>> start(String accountId) async {
    if (_engine.leaders.isEmpty) {
      return Err(
        ApiError(
          code: .conflict,
          message: 'This server has too few cards for a draft.',
        ),
      );
    }
    return await _repository.runTx((tx) async {
      final row = await _load(tx, accountId);
      if (row == null) {
        await _repository.insert(tx, accountId, _newRun());
      } else if (row.matchId == null &&
          (row.run.isOver || _engine.repaired(row.run) == null)) {
        await _repository.replace(
          tx,
          accountId,
          _newRun(),
          best: _bestAfter(row.best, row.run),
        );
      } else {
        return Ok(_dtoOf(row));
      }
      return Ok(_dtoOf(await _load(tx, accountId)));
    });
  }

  /// Takes the step of [accountId] that [request] asks for. One for another run
  /// or an earlier offer changes nothing.
  Future<ApiResult<OnlineArenaDto>> take(
    String accountId,
    ArenaStepRequest request,
  ) => _repository.runTx((tx) async {
    final row = await _load(tx, accountId);
    final run = row == null ? null : _engine.repaired(row.run);
    if (row == null || run == null || row.runId != request.runId) {
      return Ok(_dtoOf(row));
    }
    if (row.matchId != null) {
      return Err(
        ApiError(code: .conflict, message: 'Finish your match first.'),
      );
    }
    final next = _engine.take(run, request.step, seen: request.seen);
    if (identical(next, run)) {
      return Ok(_dtoOf(row));
    }
    final saved = row.withRun(_reseeded(next), best: _bestOf(row.best, next));
    await _repository.save(tx, saved);
    return Ok(_dtoOf(saved));
  });

  /// Looks for an opponent for [accountId], who waits if there is none yet.
  Future<ApiResult<OnlineArenaDto>> findOpponent(String accountId) async {
    String? started;
    final result = await _repository.runTx<ApiResult<OnlineArenaDto>>((
      tx,
    ) async {
      await MatchRepository.lockStarts(tx);
      if (await MatchRepository.whyRemoved(tx, [accountId]) case final error?) {
        return Err(error);
      }
      final row = await _load(tx, accountId);
      final run = row == null ? null : _engine.repaired(row.run);
      // The last answer, with the match in it, may not have arrived.
      if (row == null ||
          run == null ||
          row.matchId != null ||
          _engine.stageOf(run) != .match) {
        return Ok(_dtoOf(row));
      }
      if (await MatchRepository.arePlaying(tx, [accountId])) {
        return Err(
          ApiError(
            code: .conflict,
            message:
                'Finish or rejoin your active match before starting another.',
          ),
        );
      }
      final deck = _engine.deckOf(run, forMatch: true);
      if (validateDeck(deck, _catalog).firstOrNull case final issue?) {
        return Err(
          ApiError(
            code: .validationFailed,
            message: 'Your deck is not legal: ${issue.message}',
          ),
        );
      }
      final now = clock().toUtc();
      final askedAfter = now.subtract(patience);
      final waiting = ArenaRow(
        accountId: accountId,
        runId: row.runId,
        run: run,
        best: row.best,
        waitingSince: switch (row) {
          ArenaRow(:final waitingSince?, :final askedAt?)
              when !askedAt.isBefore(askedAfter) =>
            waitingSince,
          _ => now,
        },
        askedAt: now,
      );
      for (final other in await _repository.findOpponents(
        tx,
        waiting,
        now: now,
        askedAfter: askedAfter,
        step: OnlineArenaDto.waitPerWin,
      )) {
        // The cards can have changed since they began to wait.
        final otherRun = _engine.repaired(other.run);
        if (otherRun == null || _engine.stageOf(otherRun) != .match) {
          continue;
        }
        final otherDeck = _engine.deckOf(otherRun, forMatch: true);
        if (validateDeck(otherDeck, _catalog).isNotEmpty) {
          continue;
        }
        final MatchRow match;
        switch (await _matches.insertValidatedMatch(
          tx,
          mode: 'arena',
          p1AccountId: other.accountId,
          p2AccountId: accountId,
          p1Deck: otherDeck,
          p2Deck: deck,
          allowSpectators: true,
        )) {
          case Err(:final error):
            return Err(error);
          case Ok(:final value):
            match = value;
        }
        await _repository.save(
          tx,
          other.withRun(otherRun, best: other.best, matchId: match.id),
        );
        final mine = row.withRun(run, best: row.best, matchId: match.id);
        await _repository.save(tx, mine);
        started = match.id;
        return Ok(_dtoOf(mine));
      }
      await _repository.save(tx, waiting);
      return Ok(_dtoOf(waiting));
    });
    if (started case final matchId?) {
      await _matches.loadMatch(matchId);
      onMatchStarted?.call();
    }
    return result;
  }

  /// Stops looking for an opponent for [accountId].
  Future<OnlineArenaDto> stop(String accountId) =>
      _repository.runTx((tx) async {
        // After a search that is still on its way, or that would undo this.
        await MatchRepository.lockStarts(tx);
        final row = await _load(tx, accountId);
        if (row == null || row.waitingSince == null) {
          return _dtoOf(row);
        }
        final stopped = row.withRun(row.run, best: row.best);
        await _repository.save(tx, stopped);
        return _dtoOf(stopped);
      });

  /// The run of [accountId], with the result of its match once that is over.
  Future<ArenaRow?> _load(TxSession tx, String accountId) async {
    final row = await _repository.load(tx, accountId);
    final matchId = row?.matchId;
    if (row == null || matchId == null) {
      return row;
    }
    final (:isOver, :hasWon) = await _repository.matchEnd(
      tx,
      matchId: matchId,
      accountId: accountId,
    );
    if (!isOver) {
      return row;
    }
    final id = _engine.matchIdOf(row.run);
    // Without a winner, as when the cards have changed, it counts for nobody.
    final run = hasWon == null || id == null
        ? row.run
        : _reseeded(_engine.finishMatch(row.run, matchId: id, hasWon: hasWon));
    final counted = row.withRun(run, best: _bestOf(row.best, run));
    await _repository.save(tx, counted);
    return counted;
  }

  /// The best result, with that of [run] if it is over.
  static int? _bestOf(int? best, ArenaRun run) =>
      run.isOver ? _bestAfter(best, run) : best;

  /// The best result once [run] does not go on. One without a match has none.
  static int? _bestAfter(int? best, ArenaRun run) =>
      run.wins + run.losses > 0 ? max(best ?? 0, run.wins) : best;

  OnlineArenaDto _dtoOf(ArenaRow? row) {
    if (row == null) {
      return const OnlineArenaDto();
    }
    final run = _engine.repaired(row.run);
    if (run == null) {
      return OnlineArenaDto(best: row.best, isLost: !row.run.isOver);
    }
    final offer = _engine.offerIn(run);
    return OnlineArenaDto(
      run: OnlineArenaRunDto(
        id: row.runId,
        run: run,
        leaderIds: [
          if (_engine.stageOf(run) == .leader)
            for (final leader in _engine.leaderOffers(run)) leader.id,
        ],
        cardIds: [...?offer?.cards.map((card) => card.id)],
        tier: offer?.tier ?? .normal,
      ),
      best: row.best,
      // An app that was closed while it searched does not go on with that when
      // it opens much later.
      waitedMs: switch (row) {
        ArenaRow(:final waitingSince?, :final askedAt?)
            when clock().difference(askedAt) <= patience =>
          max(0, clock().difference(waitingSince).inMilliseconds),
        _ => null,
      },
      matchId: row.matchId,
    );
  }
}
