import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

import '../reviewers/review_job.dart';

/// Starts with a [CardCatalog]. It answers each [ReviewJob] with its
/// [ReviewNews], and each [ThreadQuestion] once.
void Function(Map<String, Object?> json) think(
  String cards,
  void Function(Map<String, Object?> json) answer,
) {
  final catalog = CardCatalog.fromJson((jsonDecode(cards) as Map).cast());
  final thinker = ThreadThinker(catalog);
  return (json) {
    if (ThreadQuestion.isIn(json)) {
      answer(thinker.answer(ThreadQuestion.fromJson(json)));
    } else {
      for (final news in ReviewJob.fromJson(json).run(catalog)) {
        answer(news.toJson());
      }
    }
  };
}

/// One question to a thread that thinks about matches: for advice to the player
/// at [seat], or with a [kind] for the next move of such a bot there.
@immutable
class const ThreadQuestion({
  required final ReplayRecord record,
  required final PlayerSeat seat,
  final BotKind? kind,
}) {
  /// Decodes what [toJson] wrote.
  factory ThreadQuestion.fromJson(Map<String, Object?> json) => ThreadQuestion(
    record: ReplayRecord.fromJson((json['record']! as Map).cast()),
    seat: PlayerSeat.fromName(json['about']! as String),
    kind: switch (json['bot']) {
      final String name => (
        difficulty: BotDifficulty.fromName(name),
        style: BotStyle.values.byName(json['style']! as String),
      ),
      _ => null,
    },
  );

  /// Whether [json] is one, and not a job of a review.
  static bool isIn(Map<String, Object?> json) => json.containsKey('about');

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'about': seat.name,
    'record': record.toJson(),
    if (kind case (:final difficulty, :final style)) ...{
      'bot': difficulty.name,
      'style': style.name,
    },
  };
}

/// What answers each [ThreadQuestion] on the other thread. It keeps the match
/// that it was asked about last.
class ThreadThinker(final CardCatalog catalog) {
  /// How long the bot thinks about one decision, while the app goes on. With a
  /// trained network, 18 guesses won 54.8% ±2.7 of 640 matches against 6, with
  /// the turn after this one 54.1% ±1.7 of 1,600 more against 18 without it,
  /// and 54 guesses 52.0% ±1.6 of 1,760 against 18. A decision takes 0.2
  /// seconds on average in Chrome.
  static const botEffort = PlanningEffort(guesses: 54, answer: .3);

  late final _coach = MatchCoach(catalog);
  late final _bot = MatchBot(catalog, effort: botEffort);

  /// The `advice` or the `move`.
  Map<String, Object?> answer(ThreadQuestion question) {
    final ThreadQuestion(:record, :seat, :kind) = question;
    return kind == null
        ? {'advice': ?_coach.adviseIn(record, seat)?.toJson()}
        : {'move': _bot.decideIn(record, seat, kind).toJson()};
  }
}
