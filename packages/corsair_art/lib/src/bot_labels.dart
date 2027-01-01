import 'package:corsair_core/corsair_core.dart';

/// Human-readable display label for a [BotDifficulty] tier.
String soloDifficultyLabel(BotDifficulty difficulty) => switch (difficulty) {
  .novice => 'Novice',
  .standard => 'Standard',
  .tactical => 'Tactical',
  .planning => 'Planning',
};

/// Concise gameplay description for a [BotDifficulty] tier.
String soloDifficultyDescription(BotDifficulty difficulty) =>
    switch (difficulty) {
      .novice =>
        'Forgiving: sometimes forgets to defend itself. '
            'Good for learning a new deck.',
      .standard => 'A fair match: attacks and defends sensibly.',
      .tactical => 'Hard: thinks a few moves ahead before it acts.',
      .planning =>
        'The strongest: tries out how its turn can go before it acts.',
    };
