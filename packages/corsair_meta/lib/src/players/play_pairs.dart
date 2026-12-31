import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';

/// Starts with a [CardCatalog] and plays each [MatchPair] that it is asked. The
/// answer is its [MatchupRecord].
void Function(Map<String, Object?> pair) playPairs(
  String cards,
  void Function(Map<String, Object?> record) answer,
) {
  final catalog = CardCatalog.fromJson((jsonDecode(cards) as Map).cast());
  return (pair) => answer(MatchPair.fromJson(pair).play(catalog).toJson());
}
