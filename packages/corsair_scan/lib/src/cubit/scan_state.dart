import 'dart:ui' as ui;

import 'package:meta/meta.dart';

import '../scanned_deck.dart';

/// Where the player is on the way from a picture to a deck.
@immutable
sealed class const ScanState();

/// Waits for a picture.
final class const ScanWaiting({
  /// Why the last one did not work.
  final String? problem,
}) extends ScanState;

/// Reads a picture.
final class const ScanReading({
  /// `null` until it is open.
  final ui.Image? picture,
}) extends ScanState;

/// Has read a picture. The player checks the deck.
final class const ScanReady({
  required final ui.Image picture,
  required final ScannedDeck deck,
}) extends ScanState;
