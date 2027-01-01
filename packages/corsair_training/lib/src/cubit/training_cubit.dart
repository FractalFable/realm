import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../findings/weak_spots.dart';
import '../repositories/findings_store.dart';
import '../repositories/played_matches.dart';
import 'training_state.dart';

/// Lets the bot look at the player's matches, one after the other, and says what
/// they have in common. What it found in a match stays on the device, so this
/// goes on with the next one the next time.
class TrainingCubit extends Cubit<TrainingState> {
  /// Creates the cubit. Call [look] next.
  TrainingCubit({
    required this._catalog,
    required this._matches,
    required this._store,
    required this._openReviewer,
    MomentFilter filter = everyMoment,
  }) : super(
         TrainingState(spots: WeakSpots(const [], const {}), filter: filter),
       );

  final CardCatalog _catalog;
  final PlayedMatches _matches;
  final FindingsStore _store;
  final OpenMoveReviewer _openReviewer;
  MoveReviewer? _reviewer;

  late final List<PlayedResult> _results;
  late final Set<String> _known;
  late Map<String, MatchFindings> _findings;
  int _waiting = 0;
  int _changed = 0;
  int _failed = 0;

  /// Looks at every match that is new, the newest first.
  Future<void> look() async {
    _results = _matches.results();
    _known = {for (final result in _results) result.id};
    final ids = {
      for (final id in _matches.ids.reversed)
        if (_known.contains(id)) id,
    };
    // Without its log, nobody can play a match again.
    _findings = _store.load()..removeWhere((id, _) => !ids.contains(id));
    final waiting = [
      for (final id in ids)
        if (!_findings.containsKey(id)) id,
    ];
    _waiting = waiting.length;
    _show(isWorking: waiting.isNotEmpty);
    for (final id in waiting) {
      // Lets the page draw.
      await Future<void>.delayed(Duration.zero);
      if (isClosed) return;
      await _lookAt(id);
      if (isClosed) return;
      _waiting--;
      _show(isWorking: _waiting > 0);
    }
    _closeReviewer();
  }

  Future<void> _lookAt(String id) async {
    try {
      final match = _matches.load(id);
      // It went away meanwhile, as when the player signs out.
      if (match == null) return;
      if (!match.goesTheSameWith(_catalog)) {
        _changed++;
        return;
      }
      final reviewer = _reviewer ??= _openReviewer(_catalog);
      final moves = await reviewer.review(match.record, .p1);
      final ids = _matches.ids.toSet();
      if (isClosed || !ids.contains(id)) return;
      _findings = {
        ..._findings,
        // Another tab can have solved a moment meanwhile.
        ..._store.load(),
        id: MatchFindings(
          decisions: moves.length,
          moves: [
            for (final move in moves)
              if (move.better != null) move,
          ],
        ),
      }..removeWhere((id, _) => !ids.contains(id) || !_known.contains(id));
      _store.save(_findings);
      // One match that breaks the rules of today must not hide the others.
    } on Object catch (error, trace) {
      _failed++;
      if (!isClosed) addError(error, trace);
    }
  }

  void _show({required bool isWorking}) => emit(
    TrainingState(
      spots: WeakSpots(_results, _findings),
      played: _results.length,
      reviewed: _findings.length,
      waiting: _waiting,
      changed: _changed,
      failed: _failed,
      decisions: _findings.values.fold(0, (sum, f) => sum + f.decisions),
      isWorking: isWorking,
      filter: state.filter,
    ),
  );

  /// Shows only some moments, or all of them if [filter] is there already.
  void choose(MomentFilter filter) =>
      emit(state.withFilter(state.filter == filter ? everyMoment : filter));

  void _closeReviewer() {
    _reviewer?.close();
    _reviewer = null;
  }

  @override
  Future<void> close() {
    _closeReviewer();
    return super.close();
  }
}
