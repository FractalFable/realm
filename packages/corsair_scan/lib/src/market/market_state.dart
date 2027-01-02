import 'dart:ui' as ui;

import 'package:corsair_vision/corsair_vision.dart';
import 'package:meta/meta.dart';

/// A screenshot of the player.
@immutable
sealed class const MarketShot({
  /// Tells it from the others, also after they move.
  required final int id,
});

/// Waits for its turn, or is being read.
final class const ShotReading({required super.id}) extends MarketShot;

/// Is of no use.
final class const ShotFailed({required super.id, required final String problem})
    extends MarketShot;

/// Has been read.
final class const ShotReady({
  required super.id,
  required final ui.Image picture,

  /// What was read in it.
  required final MarketPage page,

  /// What the player says about some of its rows. `null` means that it is none.
  final Map<int, MarketRow?> fixes = const {},

  /// Rows that the player added. Their places go on after those of [page].
  final List<MarketRow> added = const [],
}) extends MarketShot;

/// All screenshots, in the order in which the player added them.
@immutable
class const MarketState({
  final List<MarketShot> shots = const [],

  /// Whether one set of cards is enough for all wants lists.
  final bool isShared = false,

  /// The first screenshots of the lists that the player has moved, in their new
  /// order. They come before the others.
  final List<int> order = const [],
});
