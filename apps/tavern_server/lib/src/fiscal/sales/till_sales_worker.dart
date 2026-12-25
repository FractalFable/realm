import 'dart:async';

import 'package:tavern_core/tavern_core.dart';

import '../pos_fiscal_provider.dart';
import 'till_reports.dart';
import 'till_sales_repository.dart';

/// Reads what the venue's till sold, once each day is over, and the last month
/// when the till is new.
class TillSalesWorker(
  final TillSalesRepository _sales, {

  /// The venue's till, or `null` if there is no key for one.
  required final Future<TillReports?> Function() _till,

  /// Told about every failure. It never has credentials in it.
  final void Function(Object error)? _onError,
  final DateTime Function() _now = DateTime.now,
  final Duration _pause = const Duration(minutes: 30),
}) {
  Timer? _timer;
  Future<void>? _running;
  bool _isStopped = false;
  bool _hasToRunAgain = false;

  /// How far back it reads. Statistics show up to a month.
  static const daysBack = tillDaysBack;

  /// For how long an empty day is read again. The till may not have been ready,
  /// but venues are also closed on some days.
  static const _retryDays = 3;

  /// Looks for missing days now, and every half hour from now on.
  void start() {
    if (_timer == null) {
      _timer = Timer.periodic(_pause, (_) => _run());
      _run();
    }
  }

  /// Looks for missing days now, or once the current round is over, because that
  /// one may still have an old key. Does nothing before [start].
  void runSoon() {
    if (_timer == null || _isStopped) {
      return;
    }
    _hasToRunAgain = _running != null;
    _run();
  }

  void _run() => _running ??= _runSafely().whenComplete(() => _running = null);

  /// Stops after the current day.
  Future<void> stop() async {
    _isStopped = true;
    _timer?.cancel();
    await _running;
  }

  Future<void> _runSafely() async {
    do {
      _hasToRunAgain = false;
      try {
        await runOnce();
        // The next round has to come, whatever went wrong in this one.
        // ignore: avoid_catches_without_on_clauses
      } catch (e) {
        _onError?.call(e);
      }
    } while (_hasToRunAgain && !_isStopped);
  }

  /// Reads every day that is missing. What fails is tried again in the next
  /// round, and does not keep the other days waiting.
  Future<void> runOnce() async {
    final till = await _till();
    if (till == null) {
      return;
    }
    final last = lastFinishedDay(_now());
    DateTime before(int days) =>
        DateTime.utc(last.year, last.month, last.day - days);
    final missing = await _sales.missing(
      till.tillId,
      from: before(daysBack - 1),
      to: last,
      retryFrom: before(_retryDays - 1),
      retryAfter: const Duration(hours: 3),
    );
    var failures = 0;
    for (final day in missing) {
      if (_isStopped) {
        return;
      }
      try {
        await _sales.save(till.tillId, day, await till.salesOn(day));
        failures = 0;
      } on Exception catch (e) {
        _onError?.call('${day.toIso8601String().substring(0, 10)}: $e');
        // By then it is not the day, but the till or the database.
        if (++failures == 3 || e is FiscalAccessDenied) {
          return;
        }
      }
    }
  }

  /// The last day whose sales no longer change.
  ///
  /// The only till so far is in Slovenia, which is ahead of UTC. So a day that is
  /// over in UTC is over there too, and three hours later the staff have finished
  /// it in the till.
  static DateTime lastFinishedDay(DateTime now) {
    final utc = now.toUtc().subtract(const Duration(hours: 3));
    return DateTime.utc(utc.year, utc.month, utc.day - 1);
  }
}
