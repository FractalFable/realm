import 'package:meta/meta.dart';

import 'bot_style.dart';
import 'deck.dart';
import 'solo_bot.dart';

/// A bot at the table: what it plays, and how.
@immutable
class const BotPlayer({
  required final DeckList deck,
  final BotDifficulty difficulty = .standard,

  /// Only matters at [BotDifficulty.planning].
  final BotStyle style = .balanced,
});
