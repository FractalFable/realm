import 'package:meta/meta.dart';

/// One thing that a player does in a run between its matches. `ArenaEngine.take`
/// does it, on the device or on the server.
@immutable
sealed class ArenaStep {
  const ArenaStep();

  /// Decodes what [toJson] wrote. Throws if [json] is something else.
  factory ArenaStep.fromJson(Map<String, Object?> json) =>
      switch (json['kind']) {
        'leader' => ChooseArenaLeader(json['leaderId']! as String),
        'pick' => PickArenaCard(json['cardId']! as String),
        'trade' => TradeArenaCard(
          takes: json['takes']! as String,
          gives: json['gives']! as String,
        ),
        'skip' => const SkipArenaTrade(),
        'retire' => const RetireFromArena(),
        final other => throw ArgumentError.value(
          other,
          'kind',
          'Unknown ArenaStep kind.',
        ),
      };

  /// Encodes this step to JSON.
  Map<String, Object?> toJson();
}

/// Takes one of the Leaders on offer.
final class const ChooseArenaLeader(final String leaderId) extends ArenaStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'leader', 'leaderId': leaderId};
}

/// Takes a card from the offer of the draft.
final class const PickArenaCard(final String cardId) extends ArenaStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'pick', 'cardId': cardId};
}

/// Puts [takes], a card on offer after a match, in the place of [gives].
final class const TradeArenaCard({
  required final String takes,
  required final String gives,
}) extends ArenaStep {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'trade',
    'takes': takes,
    'gives': gives,
  };
}

/// Takes nothing from the offer after a match.
final class const SkipArenaTrade() extends ArenaStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'skip'};
}

/// Ends the run early.
final class const RetireFromArena() extends ArenaStep {
  @override
  Map<String, Object?> toJson() => {'kind': 'retire'};
}
