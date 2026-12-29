import 'dart:async';

import 'package:corsair_core/corsair_core.dart';

/// Answers when the test says so.
class FakeCoach implements Coach {
  final List<
    ({ReplayRecord record, PlayerSeat seat, Completer<CoachAdvice?> answer})
  >
  asked = [];
  bool isClosed = false;

  @override
  Future<CoachAdvice?> advise(ReplayRecord record, PlayerSeat seat) {
    final answer = Completer<CoachAdvice?>();
    asked.add((record: record, seat: seat, answer: answer));
    return answer.future;
  }

  @override
  void close() => isClosed = true;
}

/// Advice to play nothing, called [move].
CoachAdvice adviceTo(String move) => CoachAdvice(
  ideas: [CoachIdea(action: const EndMainPhaseAction(), move: move)],
);
