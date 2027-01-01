import 'package:corsair_core/corsair_core.dart';

/// What moves have in common for which the bot knew something better. In the
/// order of this list if two cost the same.
enum Habit {
  /// The attacks of a turn could have won the match.
  missedWin,
  gaveUp,
  endedTurn,
  letThrough,
  defended,

  /// Attacked at all, or before something else.
  attackedEarly,
  attackedOther,
  played,
  energy,
  ability,
  choice,
  hand;

  /// That of [move], which has something better.
  static Habit of(ReviewedMove move) => switch ((move.kind, move.betterKind)) {
    _ when move.winMissed != null => .missedWin,
    (.giveUp, _) => .gaveUp,
    (.endTurn, _) => .endedTurn,
    (.letThrough, _) => .letThrough,
    (.block || .counter, _) => .defended,
    (.attack, .attack) => .attackedOther,
    (.attack, _) => .attackedEarly,
    (.play, _) => .played,
    (.energy, _) => .energy,
    (.ability, _) => .ability,
    (.choice, _) => .choice,
    (.hand, _) => .hand,
  };

  /// What it is about, as a short heading.
  String title(GameWords words) => switch (this) {
    .missedWin => 'Wins within reach',
    .gaveUp => 'Giving up',
    .endedTurn => 'Ending the turn',
    .letThrough => 'Letting attacks through',
    .defended => 'Stopping attacks',
    .attackedEarly => 'When to attack',
    .attackedOther => 'What to attack',
    .played => 'Which card to play',
    .energy => 'Where ${words.energy} goes',
    .ability => 'Using abilities',
    .choice => 'Choices for effects',
    .hand => 'The first hand',
  };

  /// What the bot would have done in such moments.
  String about(GameWords words) => switch (this) {
    .missedWin => 'The attacks of the turn could have won the match.',
    .gaveUp => 'The bot still saw a good chance.',
    .endedTurn => 'The bot had something more to do first.',
    .letThrough => 'The bot would have stopped the attack.',
    .defended =>
      'The bot would have let it through, or stopped it another way.',
    .attackedEarly => 'The bot would have done something else first.',
    .attackedOther => 'The bot would have picked another attack.',
    .played =>
      'The bot would have played another card, or done something else '
          'first.',
    .energy => 'The bot would have given it elsewhere, or used it otherwise.',
    .ability => 'The bot would have waited, or done something else.',
    .choice => 'The bot would have chosen something else.',
    .hand => 'The bot would have decided the other way.',
  };
}
