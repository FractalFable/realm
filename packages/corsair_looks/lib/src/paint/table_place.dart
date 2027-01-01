import 'package:corsair_core/corsair_core.dart';
import 'package:meta/meta.dart';

/// A place on the table from which, or to which, something can move.
extension type const TablePlace._(String id) {
  /// Where a card is, in play or in a hand that can be seen.
  new card(String instanceId) : id = 'card:$instanceId';

  new life(PlayerSeat seat) : id = 'life:${seat.name}';
  new deck(PlayerSeat seat) : id = 'deck:${seat.name}';
  new trash(PlayerSeat seat) : id = 'trash:${seat.name}';

  /// A hand whose cards cannot be seen.
  new hand(PlayerSeat seat) : id = 'hand:${seat.name}';
  new energy(PlayerSeat seat) : id = 'energy:${seat.name}';

  /// A place for a Character on the side at the bottom, from the left.
  new spot(int index) : id = 'spot:$index';

  /// The picture of [new energy], where there is one.
  new energyArt(PlayerSeat seat) : id = 'energyArt:${seat.name}';

  /// The middle between the boards, as large as a card. From there comes a
  /// Character for which its player has just chosen a place.
  const new middle() : id = 'middle';

  /// Both boards together, as much of them as can be seen.
  const new boards() : id = 'boards';

  bool get isCard => id.startsWith('card:');
}

/// Energy that a player got from its deck or returned to it.
@immutable
class const EnergyMove({
  required final bool isGain,

  /// How much it was.
  required final int amount,

  /// What is in the deck afterwards.
  required final int left,

  /// Whether it arrived rested, or was rested when it left.
  final bool isRested = false,
});
