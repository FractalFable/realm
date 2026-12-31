import 'package:realm_web_worker/background.dart';

import 'think.dart';

/// Opens a thread that starts with the pieces of a card catalog and answers what
/// [think] can. It is lost when an answer takes longer than [patience].
BackgroundThread openReviewThread(
  Iterable<String> cards, {
  Duration patience = const Duration(seconds: 30),
}) => openBackground(
  think,
  script: 'packages/corsair_review/assets/review_worker.js',
  start: cards,
  patience: patience,
);
