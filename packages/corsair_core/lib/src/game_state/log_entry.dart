part of '../game_state.dart';

/// The parts of a [GameState] as they were when its log was last complete.
@immutable
class const LogMark._({
  required final PlayerBoardState p1,
  required final PlayerBoardState p2,
  required final List<StatModifier> powerModifiers,
  required final List<StatModifier> costModifiers,
  required final List<KeywordModifier> keywordModifiers,
  required final List<Restriction> restrictions,
  required final PendingPrompt? prompt,

  /// Another one in the match means that a deck was shuffled since then.
  required final int rngState,

  /// What did not happen since then, and why. The engine adds to it.
  required final List<String> notes,

  /// Cards that leave a hand because chance picked them. The engine adds them
  /// right before they go.
  required final Set<String> byChance,
}) {
  /// The mark of [state] as it is now.
  factory LogMark.of(GameState state, List<String> notes) => LogMark._(
    p1: state.p1,
    p2: state.p2,
    powerModifiers: state.powerModifiers,
    costModifiers: state.costModifiers,
    keywordModifiers: state.keywordModifiers,
    restrictions: state.restrictions,
    prompt: state.pendingPrompt,
    rngState: state.rngState,
    notes: notes,
    byChance: {},
  );

  /// The board that [seat] had.
  PlayerBoardState boardOf(PlayerSeat seat) => seat == .p1 ? p1 : p2;

  /// Whether nothing of this has changed in [state].
  bool isOf(GameState state) =>
      identical(p1, state.p1) &&
      identical(p2, state.p2) &&
      identical(powerModifiers, state.powerModifiers) &&
      identical(costModifiers, state.costModifiers) &&
      identical(keywordModifiers, state.keywordModifiers) &&
      identical(restrictions, state.restrictions) &&
      identical(prompt, state.pendingPrompt);
}

/// Something that happened in a match.
///
/// In a [GameState] an entry can have a [hidden] text, which names cards that
/// not everybody sees. `projectGameState` takes it out, so [message],
/// [sourceInstanceId], and [targetInstanceIds] must never tell such a card.
@immutable
class const GameLogEntry({
  required final int sequence,
  required final int turnNumber,
  required final PlayerSeat? actor,
  required final String type,

  /// What everybody may know. Players are called `P1` and `P2` in it, see
  /// [textFor]. Empty if nobody is to see that anything happened.
  required final String message,
  final String? kind,
  final String? sourceInstanceId,
  final List<String> targetInstanceIds = const [],

  /// The ability of the source that did it.
  final String? abilityId,

  /// The same as [message] with everything that is hidden, or `null` if there
  /// is no more to say.
  final String? hidden,

  /// The player who sees [hidden] instead of [message], if any does.
  final PlayerSeat? hiddenFor,

  /// The IDs of the cards that [actor] showed to both players, or that went
  /// from a deck to the trash, or from a hand by chance, where both players see
  /// them. Not which copies
  /// they are, because those can go back to where nobody may follow them.
  final List<String> revealedCardIds = const [],
}) {
  /// Decodes a [GameLogEntry] from JSON (lenient for older/newer payloads).
  factory GameLogEntry.fromJson(Map<String, Object?> json) => GameLogEntry(
    sequence: json['sequence']! as int,
    turnNumber: json['turnNumber']! as int,
    actor: switch (json['actor']) {
      final String s => PlayerSeat.fromName(s),
      _ => null,
    },
    type: json['type']! as String,
    message: json['message']! as String,
    kind: switch (json['kind']) {
      final String s when s.isNotEmpty => s,
      _ => null,
    },
    sourceInstanceId: switch (json['sourceInstanceId']) {
      final String s when s.isNotEmpty => s,
      _ => null,
    },
    targetInstanceIds: List.unmodifiable([
      if (json['targetInstanceIds'] case final List<Object?> raw)
        for (final item in raw)
          if (item is String && item.isNotEmpty) item,
    ]),
    abilityId: json['abilityId'] as String?,
    hidden: json['hidden'] as String?,
    hiddenFor: switch (json['hiddenFor']) {
      final String seat => PlayerSeat.fromName(seat),
      _ => null,
    },
    revealedCardIds: List.unmodifiable([
      if (json['revealedCardIds'] case final List<Object?> raw)
        ...raw.whereType<String>(),
    ]),
  );

  static final _player = RegExp(r"\bP([12])\b('s)?");

  /// Everything that is known about it, also what is [hidden].
  String get fullMessage => hidden ?? message;

  /// This entry as [seat] sees it, or somebody who only watches if that is
  /// `null`. `null` if they see nothing of it.
  GameLogEntry? seenBy(PlayerSeat? seat) {
    final text = seat != null && seat == hiddenFor ? fullMessage : message;
    return text.isEmpty
        ? null
        : hidden == null
        ? this
        : GameLogEntry(
            sequence: sequence,
            turnNumber: turnNumber,
            actor: actor,
            type: type,
            message: text,
            kind: kind,
            sourceInstanceId: sourceInstanceId,
            targetInstanceIds: targetInstanceIds,
            abilityId: abilityId,
            revealedCardIds: revealedCardIds,
          );
  }

  /// [message] with names for the players. The one in seat [you] is called
  /// "you".
  String textFor({
    required String p1Handle,
    required String p2Handle,
    PlayerSeat? you,
  }) => partsFor(
    p1Handle: p1Handle,
    p2Handle: p2Handle,
    you: you,
  ).map((part) => part.text).join();

  /// The same as [textFor] in parts, each with the player that it names, if it
  /// names one.
  List<({String text, PlayerSeat? player})> partsFor({
    required String p1Handle,
    required String p2Handle,
    PlayerSeat? you,
  }) {
    final parts = <({String text, PlayerSeat? player})>[];
    var from = 0;
    void plainUntil(int end) {
      if (end > from) {
        parts.add((text: message.substring(from, end), player: null));
      }
    }

    for (final match in _player.allMatches(message)) {
      plainUntil(match.start);
      from = match.end;
      final seat = match[1] == '1' ? PlayerSeat.p1 : PlayerSeat.p2;
      final owns = match[2] != null;
      if (seat == you) {
        final word = owns ? 'your' : 'you';
        parts.add((
          text: match.start == 0 ? 'Y${word.substring(1)}' : word,
          player: seat,
        ));
      } else {
        parts.add((text: seat == .p1 ? p1Handle : p2Handle, player: seat));
        if (owns) parts.add((text: "'s", player: null));
      }
    }
    plainUntil(message.length);
    return parts;
  }

  /// Encodes this entry to JSON.
  Map<String, Object?> toJson() => {
    'sequence': sequence,
    'turnNumber': turnNumber,
    if (actor != null) 'actor': actor!.name,
    'type': type,
    'message': message,
    if (kind != null) 'kind': kind,
    if (sourceInstanceId != null) 'sourceInstanceId': sourceInstanceId,
    if (targetInstanceIds.isNotEmpty) 'targetInstanceIds': targetInstanceIds,
    if (abilityId != null) 'abilityId': abilityId,
    if (hidden != null) 'hidden': hidden,
    if (hiddenFor != null) 'hiddenFor': hiddenFor!.name,
    if (revealedCardIds.isNotEmpty) 'revealedCardIds': revealedCardIds,
  };
}
