import 'dart:typed_data';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';

import 'table_state.dart';

/// A replay with what is needed to play on from it.
typedef OpenReplay = ({
  ReplayRecord record,
  String p1Handle,
  String p2Handle,

  /// `goldfish` if the opponent only passed, `bothSides` if one player had both,
  /// and otherwise `soloBot`.
  TableMode mode,

  /// How well the bot played, or `null` if it was a person.
  BotDifficulty? difficulty,

  /// What the bot likes.
  BotStyle style,

  /// Who plays, if both are bots. Then there is no `difficulty`.
  ({BotPlayer p1, BotPlayer p2})? bots,

  /// See [TableActive.replayOwnSeat].
  PlayerSeat? own,

  /// See [TableActive.looks].
  Map<PlayerSeat, MatchLook>? looks,
  Map<String, Uint8List> lookPictures,
});
