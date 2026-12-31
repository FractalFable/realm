import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';

import '../cubit/table_state.dart';
import '../table_changes.dart';

/// The sounds of the game. Each is a file with its name in `sounds/`.
enum TableSound(
  /// How loud this is next to the others, from 0 to 1.
  final double loudness,
) {
  /// Something was pressed.
  tap(0.35),
  shuffle(0.8),
  draw(0.6),
  play(0.8),
  discard(0.5),
  energy(0.6),

  /// An ability or a used card does something.
  ability(0.45),
  attack(0.7),
  block(0.7),
  counter(0.6),
  fendedOff(0.7),
  hit(0.9),

  /// A Leader lost Life.
  damage(1),
  knockOut(0.8),
  yourTurn(0.5),

  /// The other player sent a reaction.
  reaction(0.5),

  /// The player tried what is not possible.
  refused(0.5),

  /// Energy is taken from its pool, which sounds like what it looks like. They
  /// are played higher for each one that is already held.
  poolBoom(0.75),
  poolCoin(0.4),
  poolBerry(0.6),

  /// What was taken from the pool lands on a card.
  poolGive(0.9),
  win(1),
  lose(1);

  /// Where the file is in the app.
  String get asset => 'packages/corsair_table/sounds/$name.mp3';
}

/// How long the last blow of a match is seen and heard before the player is told
/// who has won.
const Duration matchEndDelay = Duration(milliseconds: 900);

/// A sound, and how long after the change it is played.
typedef TimedSound = ({TableSound sound, Duration after});

/// What is heard when the table changes, at the times at which `TableEffects`
/// shows it. It says itself when a card is drawn, because many can come one by
/// one.
///
/// Both states are what the viewer may see, so no sound tells a secret.
List<TimedSound> tableSoundsBetween(TableActive before, TableActive after) => [
  ..._newReaction(before, after),
  if (after.errorBanner != null && before.errorBanner != after.errorBanner)
    _at(.refused),
  if (_isDealt(before, after))
    _at(.shuffle)
  // What was missed while the connection was gone is over.
  else if (goesOnFrom(before, after) && !before.reconnecting)
    ..._matchSounds(before, after),
];

/// What is heard when a table opens with [table].
List<TimedSound> tableSoundsAtStart(TableActive table) => [
  if (isBeforeFirstTurn(table)) _at(.shuffle),
];

TimedSound _at(TableSound sound, [int milliseconds = 0]) =>
    (sound: sound, after: Duration(milliseconds: milliseconds));

bool _isDealt(TableActive before, TableActive after) =>
    before.projectedState.matchId != after.projectedState.matchId &&
    isBeforeFirstTurn(after);

Iterable<TimedSound> _newReaction(TableActive before, TableActive after) sync* {
  final reaction = after.emotes[after.topSeat];
  if (reaction != null && reaction != before.emotes[after.topSeat]) {
    yield _at(.reaction);
  }
}

Iterable<TimedSound> _matchSounds(TableActive before, TableActive after) sync* {
  final was = before.projectedState;
  final now = after.projectedState;
  final news = now.log.skip(was.log.length).toList();
  final kinds = {
    if (newHandsBetween(was, now).isNotEmpty) TableSound.shuffle,
    for (final entry in news) ?_soundOf(entry),
  };

  // The blow comes first, and then what follows from it.
  for (final sound in kinds) {
    yield _at(sound, sound == .damage || sound == .knockOut ? 180 : 0);
  }

  final effects = tableEffectsBetween(
    was,
    now,
    isWatched: after.mode == .replay,
  );
  final wait = kinds.contains(TableSound.hit) ? 180 : 0;
  final others = <TableSound>{};
  for (final effect in effects) {
    switch (effect) {
      case CardMoved(isDrawn: true):
        break;
      case CardMoved(:final to, :final style, :final seat):
        if (_isInPlay(now, to)) {
          others.add(.play);
        } else if (style == .shown) {
          // A Counter has a sound of its own.
          if (!kinds.contains(TableSound.counter)) others.add(.play);
        } else if (to == TablePlace.trash(seat) &&
            !kinds.contains(TableSound.knockOut)) {
          others.add(.discard);
        }
      case EnergyAttached():
        others.add(.energy);
      case TurnPassed(:final seat):
        if (after.mode != .replay && seat == now.viewer.seat) {
          others.add(.yourTurn);
        }
      case CardsRevealed(:final cards)
          when cards.reason == .trashed && !kinds.contains(TableSound.knockOut):
        others.add(.discard);
      case AttackEnded() || CardsRevealed() || EnergyMoved():
        break;
    }
  }
  for (final sound in others) {
    yield _at(sound, wait);
  }
  // Also at the end of a replay, which sounds like the match did. Only the popup
  // stays away there.
  if (now.isGameOver && !was.isGameOver) {
    final seat = after.ownSeat;
    yield (
      sound: seat != null && now.winner != seat ? .lose : .win,
      after: matchEndDelay,
    );
  }
}

bool _isInPlay(ProjectedGameState state, TablePlace place) => [
  for (final seat in PlayerSeat.values) ...[
    ...state.boardOf(seat).characters,
    ?state.boardOf(seat).stage,
  ],
].any((card) => TablePlace.card(card.instanceId) == place);

TableSound? _soundOf(GameLogEntry entry) => switch (entry.type) {
  'attackDeclared' => .attack,
  'blockerDeclared' => .block,
  'counterPlayed' || 'counterEventPlayed' => .counter,
  'attackBlockedOrDefended' => .fendedOff,
  'attackHit' => .hit,
  'lifeTaken' || 'lifeTriggerRevealed' || 'lifeBanished' => .damage,
  'characterKo' => .knockOut,
  'abilityActivated' ||
  'abilityTriggered' ||
  'lifeTriggerActivated' => .ability,
  // Only the words say whether the deck was shuffled.
  'searchResolved' when entry.message.contains('shuffled') => .shuffle,
  _ => null,
};
