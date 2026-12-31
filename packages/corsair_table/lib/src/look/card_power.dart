import 'package:corsair_core/corsair_core.dart';

import 'player_look.dart';
import 'power.dart';

/// The powers that fit to each color of cards.
const _byColor = <CardColor, List<Power>>{
  .red: [.fire, .magma, .rubber],
  .green: [.slash, .strings, .petals],
  .blue: [.water, .ice, .room],
  .purple: [.poison, .smoke, .metal],
  .black: [.darkness, .aura, .sand],
  .yellow: [.lightning, .hearts, .music, .quake],
};

/// The power of [card] when it does something, from the side whose attacks look
/// like [arrow]. A Leader has that of its arrow. All others have the one that
/// the pack gives to their name in [powers], or one of their color, which is
/// always the same for cards with the same name.
Power powerOfCard(
  CardDefinition card, {
  ArrowStyle? arrow,
  Map<String, String> powers = const {},
}) {
  if (card.type == .leader) {
    if (arrow?.power case final power?) return power;
  }
  if (Power.values.asNameMap()[powers[card.name]] case final own?) return own;
  final some = _byColor[card.colors.firstOrNull ?? CardColor.red]!;
  final sum = card.name.codeUnits.fold(0, (sum, letter) => sum + letter);
  return some[sum % some.length];
}
