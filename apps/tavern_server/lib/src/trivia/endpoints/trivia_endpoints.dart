import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:relic/relic.dart' show RelicApp;
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../guests/guest_limits.dart';
import '../services/trivia_service.dart';

/// Registers the routes for the quiz. Guests play for their table, everyone who
/// works here can host it, and admins write the questions.
void registerTriviaEndpoints(
  RelicApp app,
  TriviaService trivia,
  AuthService auth, {
  required bool trustProxy,
}) {
  // Guests on the venue's Wi-Fi share one address, and while a quiz is open on
  // a phone, it asks every second.
  final reads = RateLimiter(
    maxRequests: quizReadsPerAddress,
    trustProxy: trustProxy,
  );
  final writes = RateLimiter(
    maxRequests: quizAnswersPerAddress,
    trustProxy: trustProxy,
  );
  // All phones at a table together.
  final perTable = RateLimiter(maxRequests: 60);
  final anyone = SessionAuthenticator.anyone(auth);
  final admin = SessionAuthenticator.admin(auth);
  app
    ..handle(
      getTriviaState,
      (_, body) async => Ok(await trivia.forGuests(body)),
      limiter: reads,
      maxBodyBytes: 1024,
    )
    ..handle(
      joinTrivia,
      (_, body) async => perTable.allowKey(body.tableCode.value)
          ? await trivia.join(body)
          : Err(_tooMany),
      limiter: writes,
      maxBodyBytes: 1024,
    )
    ..handle(
      answerTrivia,
      (_, body) async => perTable.allowKey(body.tableCode.value)
          ? await trivia.answer(body)
          : Err(_tooMany),
      limiter: writes,
      maxBodyBytes: 1024,
    )
    ..handleAs(
      getTriviaGame,
      // The host's screen asks again by itself after every change.
      SessionAuthenticator.inBackground(auth),
      (_, _, _) async => Ok(await trivia.forStaff()),
    )
    ..handleAs(startTrivia, anyone, (_, _, body) => trivia.start(body))
    ..handleAs(
      advanceTrivia,
      anyone,
      (_, _, body) async => Ok(await trivia.advance(body)),
    )
    ..handleAs(
      endTrivia,
      anyone,
      (_, _, body) async => Ok(await trivia.end(body)),
    )
    ..handleAs(
      getTriviaQuestions,
      anyone,
      (_, _, _) async => Ok(await trivia.loadQuestions()),
    )
    ..handleAs(
      saveTriviaQuestion,
      admin,
      (_, _, body) async =>
          (await trivia.saveQuestion(body)).map((_) => const EmptyPayload()),
    )
    ..handleAs(
      deleteTriviaQuestion,
      admin,
      (_, _, body) async =>
          (await trivia.deleteQuestion(body.id))
              .map((_) => const EmptyPayload()),
    );
}

final _tooMany = ApiError(
  code: .rateLimited,
  message: 'Too many requests from this table. Try again in a minute.',
);
