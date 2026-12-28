import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../reviewers/open_review.dart'
    if (dart.library.js_interop) '../reviewers/open_review_web.dart';
import '../reviewers/review_job.dart';
import 'match_review_state.dart';

/// Reviews the match that is open, for one player at a time.
class MatchReviewCubit extends Cubit<MatchReviewState> {
  /// Tests can give another way to open a review.
  MatchReviewCubit({this._open = openReview}) : super(MatchReviewState());

  final OpenReview _open;
  StreamSubscription<ReviewNews>? _work;

  /// Finished reviews of the open match, so that nobody waits for one twice.
  final Map<PlayerSeat, MatchReviewState> _finished = {};

  /// Shows what the player at [seat] did in [record]. Goes on if it already
  /// does, or if that failed, unless this is a try [again]. Can be called while widgets are built: the state changes later.
  Future<void> review(
    CardCatalog catalog,
    ReplayRecord record,
    PlayerSeat seat, {
    bool again = false,
  }) async {
    if (_wanted case (final wantedRecord, final wantedSeat)
        when !again && identical(wantedRecord, record) && wantedSeat == seat) {
      return;
    }
    if (!identical(_wanted?.$1, record)) {
      _finished.clear();
    }
    final wanted = _wanted = (record, seat);
    final old = _work;
    _work = null;
    // Also lets the frame end that is built now.
    await Future.wait([Future<void>.value(), ?old?.cancel()]);
    if (isClosed || !identical(_wanted, wanted)) {
      return;
    }
    if (_finished[seat] case final finished?) {
      emit(finished);
      return;
    }
    emit(MatchReviewState(record: record, seat: seat));
    final moves = <int, ReviewedMove>{};
    int? total;
    void show(ReviewProgress progress) => emit(
      MatchReviewState(
        record: record,
        seat: seat,
        progress: progress,
        total: total,
        moves: moves.values,
      ),
    );
    _work = _open(catalog, record, seat).listen(
      (news) {
        total = news.total;
        if (news.move case final move?) {
          moves[move.step] = move;
        }
        show(.working);
      },
      onError: (Object error, StackTrace trace) {
        addError(error, trace);
        _work = null;
        show(.failed);
      },
      onDone: () {
        _work = null;
        if (state.progress == .working) {
          show(.done);
          _finished[seat] = state;
        }
      },
      cancelOnError: true,
    );
  }

  /// What the last call of [review] asked for.
  (ReplayRecord, PlayerSeat)? _wanted;

  @override
  Future<void> close() async {
    await _work?.cancel();
    await super.close();
  }
}
