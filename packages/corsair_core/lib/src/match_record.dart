import 'dart:convert';

import 'package:meta/meta.dart';

import 'bot_thoughts.dart';
import 'card_catalog.dart';
import 'deck.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'match_rules.dart';
import 'projector.dart';

/// What can be wrong with a match, see [MatchProblem].
enum MatchProblemKind {
  /// A card is gone, has come from nowhere, or is in two places.
  cards,

  /// The Energy of a player does not add up.
  energy,

  /// More Characters than the rules allow.
  board,

  /// The match is not over, but nobody can do anything.
  stuck,

  /// The bot wanted something that the rules do not allow.
  botRefused,

  /// The player wanted something and was told that it cannot be done. Often
  /// right, but this is how a card that does not work looks.
  refused,

  /// The app itself failed.
  crashed,

  /// The match was played again to write its log, and with the cards and rules
  /// of that day it does not go the way it went.
  changed,
}

/// Something in a match that should not be, found while it was played.
@immutable
class const MatchProblem({
  /// How many actions there were before it.
  required final int step,
  required final MatchProblemKind kind,

  /// What is wrong, for whoever looks into it.
  required final String text,

  /// What somebody tried to do.
  final GameAction? action,
}) {
  /// Decodes what [toJson] wrote.
  factory MatchProblem.fromJson(Map<String, Object?> json) => MatchProblem(
    step: json['step']! as int,
    kind: .values.byName(json['kind']! as String),
    text: json['text']! as String,
    action: switch (json['action']) {
      final Map<String, Object?> action => GameAction.fromJson(action),
      _ => null,
    },
  );

  /// Encodes this problem to JSON.
  Map<String, Object?> toJson() => {
    'step': step,
    'kind': kind.name,
    'text': text,
    'action': ?action?.toJson(),
  };
}

/// What an action of a match led to.
@immutable
class const MatchStep({
  /// Milliseconds since the match began.
  required final int at,

  /// The [matchChecksum] after it.
  required final String check,

  /// Everything that happened, with hidden cards and reasons.
  required final List<String> log,

  /// Why the bot did it, if it was the bot and compared moves.
  final BotThoughts? bot,
}) {
  /// Decodes what [toJson] wrote.
  factory MatchStep.fromJson(Map<String, Object?> json) => MatchStep(
    at: json['at']! as int,
    check: json['check']! as String,
    log: [for (final line in json['log']! as List<Object?>) line! as String],
    bot: switch (json['bot']) {
      final Map<String, Object?> bot => BotThoughts.fromJson(bot),
      _ => null,
    },
  );

  /// Encodes this step to JSON.
  Map<String, Object?> toJson() => {
    'at': at,
    'check': check,
    'log': log,
    'bot': ?bot?.toJson(),
  };
}

/// What a match was played with, from one of its steps on.
@immutable
class const MatchVersions({
  /// How many actions there were before. Only a match that went on after an
  /// update has more than one.
  required final int step,

  /// The build of the app, or `null` if whoever built it did not say.
  required final String? app,

  /// [CardPackManifest.packId], [CardPackManifest.version], and
  /// [CardPackManifest.revision] of the cards.
  required final String pack,
  required final String packVersion,
  required final String? packRevision,
}) {
  /// Those of [catalog] and [app].
  MatchVersions.of(CardCatalog catalog, {required String? app, int step = 0})
    : this(
        step: step,
        app: app,
        pack: catalog.manifest.packId,
        packVersion: catalog.manifest.version,
        packRevision: catalog.manifest.revision,
      );

  /// Decodes what [toJson] wrote.
  factory MatchVersions.fromJson(Map<String, Object?> json) => MatchVersions(
    step: json['step']! as int,
    app: json['app'] as String?,
    pack: json['pack']! as String,
    packVersion: json['packVersion']! as String,
    packRevision: json['packRevision'] as String?,
  );

  /// Whether nothing was updated between this and [other].
  bool isSameAs(MatchVersions other) =>
      app == other.app &&
      pack == other.pack &&
      packVersion == other.packVersion &&
      packRevision == other.packRevision;

  /// This in a line, for whoever reads the log.
  String get line =>
      'App ${app ?? 'of an unknown version'}, cards $pack $packVersion'
      '${packRevision == null ? '' : ' ($packRevision)'}';

  /// Encodes this to JSON. Says it when the app is not known, so that nobody
  /// looks for it.
  Map<String, Object?> toJson() => {
    'step': step,
    'app': app,
    'pack': pack,
    'packVersion': packVersion,
    'packRevision': ?packRevision,
  };
}

/// A moment that the player marked during the match, to look into it later.
@immutable
class const MatchMark({
  /// How many actions the player had seen by then.
  required final int step,

  /// Milliseconds since the match began.
  required final int at,

  /// The table at that [step], see [describeTable].
  required final Map<String, Object?> table,
}) {
  /// Decodes what [toJson] wrote.
  factory MatchMark.fromJson(Map<String, Object?> json) => MatchMark(
    step: json['step']! as int,
    at: json['at']! as int,
    table: json['table']! as Map<String, Object?>,
  );

  /// The turn it was in, if [table] could be described.
  int? get turn => table['turn'] as int?;

  /// Encodes this mark to JSON.
  Map<String, Object?> toJson() => {'step': step, 'at': at, 'table': table};
}

/// How a match ended.
@immutable
class const MatchResult({
  required final PlayerSeat? winner,
  required final EndReason? reason,

  /// 0 if that is not known.
  required final int turns,
}) {
  /// Decodes what [toJson] wrote.
  factory MatchResult.fromJson(Map<String, Object?> json) => MatchResult(
    winner: switch (json['winner']) {
      final String seat => .values.byName(seat),
      _ => null,
    },
    reason: switch (json['reason']) {
      final String reason => .values.byName(reason),
      _ => null,
    },
    turns: json['turns']! as int,
  );

  /// How [state] ended, or `null` if it goes on.
  static MatchResult? of(GameState state) => state.isGameOver
      ? MatchResult(
          winner: state.winner,
          reason: state.endReason,
          turns: state.turnNumber,
        )
      : null;

  /// Whether a match can have ended so if it is at [end] after its last action.
  bool fits(GameState end) => end.isGameOver
      ? end.winner == winner
      : winner == null ||
            const {
              EndReason.disconnectForfeit,
              EndReason.timeLimit,
              EndReason.roundTime,
            }.contains(reason);

  /// Encodes this result to JSON.
  Map<String, Object?> toJson() => {
    'winner': ?winner?.name,
    'reason': ?reason?.name,
    'turns': turns,
  };
}

/// The private log of a match: everything that is needed to look into it later.
///
/// It names the hidden cards of both players, so nobody may see it during the
/// match. [record] plays the match again, and [steps] says what really happened
/// then, so that both can be compared after the rules have changed.
@immutable
class const MatchRecord({
  /// Tells this match from every other one, also if [ReplayRecord.matchId] was
  /// used before.
  required final String id,

  /// How it was played, such as `soloBot`.
  required final String mode,

  required final String p1Handle,
  required final String p2Handle,

  /// When it began, in milliseconds since 1970.
  required final int startedAt,

  /// The [cardsChecksum] of its decks, which tells whether a card has changed
  /// since then.
  required final String cards,
  required final ReplayRecord record,

  /// The start of the match, and one for each action of [record].
  required final List<MatchStep> steps,
  final List<MatchProblem> problems = const [],

  /// What it was played with. Empty in logs from before there was this field,
  /// and in those of a server, which only knows [ReplayRecord.packVersion].
  final List<MatchVersions> versions = const [],

  /// The moments that the player marked.
  final List<MatchMark> marks = const [],

  /// How well the bot played, if there was one.
  final String? difficulty,

  /// The name of its `BotStyle`, if it has one of its own.
  final String? style,

  /// `null` for a match that was not finished.
  final MatchResult? result,

  /// What the player wrote about it.
  final String? note,

  /// The table when the player wrote [note], see [describeTable].
  final Map<String, Object?>? table,
}) {
  /// Decodes what [toJson] wrote. Throws a [FormatException] for something else.
  factory MatchRecord.fromJson(Map<String, Object?> json) {
    if (json['format'] != format) {
      throw const FormatException('This is not a match log.');
    }
    if (json['version'] != version) {
      throw FormatException(
        'This match log has version ${json['version']}, not $version.',
      );
    }
    Iterable<Map<String, Object?>> maps(String field) =>
        (json[field]! as List<Object?>).cast();
    return MatchRecord(
      id: json['id']! as String,
      mode: json['mode']! as String,
      difficulty: json['difficulty'] as String?,
      style: json['style'] as String?,
      p1Handle: json['p1Handle']! as String,
      p2Handle: json['p2Handle']! as String,
      startedAt: json['startedAt']! as int,
      cards: json['cards']! as String,
      record: ReplayRecord.fromJson(json['record']! as Map<String, Object?>),
      steps: [for (final step in maps('steps')) MatchStep.fromJson(step)],
      problems: [for (final p in maps('problems')) MatchProblem.fromJson(p)],
      versions: [
        if (json['versions'] != null)
          for (final v in maps('versions')) MatchVersions.fromJson(v),
      ],
      marks: [
        if (json['marks'] != null)
          for (final mark in maps('marks')) MatchMark.fromJson(mark),
      ],
      result: switch (json['result']) {
        final Map<String, Object?> result => MatchResult.fromJson(result),
        _ => null,
      },
      note: json['note'] as String?,
      table: json['table'] as Map<String, Object?>?,
    );
  }

  /// The match for a replay, with the [marks] as its checkpoints. One that was
  /// set when the match was over is only for a report.
  ReplayRecord get replay => record.withCheckpoints([
    ...record.checkpoints,
    for (final mark in marks)
      if (result == null || mark.step < record.actions.length) mark.step,
  ]);

  /// What [toJson] says it is.
  static const String format = 'corsair.match-log';

  /// The version of [toJson].
  static const int version = 1;

  /// The [mode] of a match that went on from a moment of a replay, to try
  /// something else there. It says nothing about how well anybody plays.
  static const String tryMode = 'try';

  /// Whether this match still goes the way it went, action for action, with
  /// [catalog]. If not, a replay of it would show something else.
  bool goesTheSameWith(CardCatalog catalog) {
    final ReplayRecord(:p1Deck, :p2Deck, :actions) = record;
    if (steps.length != actions.length + 1 ||
        cards != cardsChecksum(catalog, [p1Deck, p2Deck])) {
      return false;
    }
    final engine = GameEngine(catalog, writesLog: false);
    var state = engine
        .createMatch(
          matchId: record.matchId,
          p1Deck: p1Deck,
          p2Deck: p2Deck,
          seed: record.seed,
          terms: record.terms,
        )
        .valueOrNull;
    for (final (i, step) in steps.indexed) {
      if (state == null || matchChecksum(state) != step.check) {
        return false;
      }
      if (i < actions.length) {
        final ReplayActionEntry(:actor, :action) = actions[i];
        state = engine.replayAction(state, actor, action).valueOrNull;
      }
    }
    return true;
  }

  /// This log with what the player wrote about it, and the [table] then.
  @visibleForTesting
  MatchRecord withNote(String? note, Map<String, Object?>? table) =>
      MatchRecord(
        id: id,
        mode: mode,
        difficulty: difficulty,
        style: style,
        p1Handle: p1Handle,
        p2Handle: p2Handle,
        startedAt: startedAt,
        cards: cards,
        record: record,
        steps: steps,
        problems: problems,
        versions: versions,
        marks: marks,
        result: result,
        note: note,
        table: table,
      );

  /// Encodes this log to JSON, with what a person looks for first at the top.
  Map<String, Object?> toJson() => {
    'format': format,
    'version': version,
    'id': id,
    if (versions.isNotEmpty) 'versions': [for (final v in versions) v.toJson()],
    'note': ?note,
    if (marks.isNotEmpty) 'marks': [for (final mark in marks) mark.toJson()],
    'problems': [for (final problem in problems) problem.toJson()],
    'mode': mode,
    'difficulty': ?difficulty,
    'style': ?style,
    'p1Handle': p1Handle,
    'p2Handle': p2Handle,
    'startedAt': startedAt,
    'result': ?result?.toJson(),
    'table': ?table,
    'cards': cards,
    'steps': [for (final step in steps) step.toJson()],
    'record': record.toJson(),
  };
}

/// Several match logs in one file.
Map<String, Object?> matchLogsToJson(Iterable<MatchRecord> logs) => {
  'format': _several,
  'version': MatchRecord.version,
  'logs': [for (final log in logs) log.toJson()],
};

/// The match logs in [json], which is one of them or [matchLogsToJson]. Throws a
/// [FormatException] for something else.
List<MatchRecord> matchLogsFromJson(Map<String, Object?> json) {
  try {
    return [
      if (json['format'] == _several)
        for (final log in json['logs']! as List<Object?>)
          MatchRecord.fromJson(log! as Map<String, Object?>)
      else
        MatchRecord.fromJson(json),
    ];
    // A field that is missing or has something else in it.
    // ignore: avoid_catching_errors
  } on Error catch (error) {
    throw FormatException('This match log is damaged: $error');
  }
}

const _several = 'corsair.match-logs';

/// Writes the [MatchRecord] of a match while it is played.
class MatchRecorder {
  /// Starts the log of the match that begins with [state].
  MatchRecorder(this._catalog, GameState state) : _state = state {
    _add(state, 0);
  }

  /// Goes on with the log [kept] of a match that is at [state] now.
  MatchRecorder.resume(this._catalog, MatchRecord kept, GameState state)
    : _state = state {
    steps.addAll(kept.steps);
    problems.addAll(kept.problems);
  }

  /// The log that the match in [record] would have had, without times. Ends
  /// with a problem at an action that is refused now. `null` if the match cannot
  /// even begin with [catalog].
  static MatchRecorder? replay(CardCatalog catalog, ReplayRecord record) {
    final engine = GameEngine(catalog);
    final state = engine
        .createMatch(
          matchId: record.matchId,
          p1Deck: record.p1Deck,
          p2Deck: record.p2Deck,
          seed: record.seed,
          terms: record.terms,
        )
        .valueOrNull;
    if (state == null) {
      return null;
    }
    final recorder = MatchRecorder(catalog, state);
    for (final ReplayActionEntry(:actor, :action) in record.actions) {
      final result = engine.replayAction(recorder.state, actor, action);
      if (result.valueOrNull case final next?) {
        recorder.acted(next, 0);
      } else {
        recorder.failed(
          .changed,
          '${actor.name} did this, and it is refused now: '
          '${result.errorOrNull?.message}',
          action: action,
        );
        break;
      }
    }
    return recorder;
  }

  /// The most problems of each kind, so that none can fill up the log or keep
  /// others out of it.
  static const _maxOfAKind = 100;

  final CardCatalog _catalog;
  GameState _state;

  /// Where the match is now.
  GameState get state => _state;

  /// See [MatchRecord.steps].
  final List<MatchStep> steps = [];

  /// See [MatchRecord.problems].
  final List<MatchProblem> problems = [];

  /// An action has led to [state], [at] milliseconds after the match began.
  /// [bot] says why, if the bot compared moves.
  void acted(GameState state, int at, {BotThoughts? bot}) =>
      _add(state, at, bot: bot);

  /// [action] was refused or failed, or nobody can go on.
  void failed(MatchProblemKind kind, String text, {GameAction? action}) {
    if (problems.where((p) => p.kind == kind).length < _maxOfAKind) {
      problems.add(
        MatchProblem(
          step: steps.length - 1,
          kind: kind,
          text: text,
          action: action,
        ),
      );
    }
  }

  void _add(GameState state, int at, {BotThoughts? bot}) {
    final before = _state;
    // The log of another match, or none, starts from the beginning.
    final known = steps.isEmpty ? 0 : before.log.length;
    steps.add(
      MatchStep(
        at: at,
        check: matchChecksum(state),
        log: [for (final entry in state.log.skip(known)) entry.fullMessage],
        bot: bot,
      ),
    );
    _state = state;
    try {
      for (final (kind, text) in findProblems(_catalog, before, state)) {
        failed(kind, text);
      }
      // A match so broken that it cannot be checked still has to go on.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      failed(.crashed, 'Checking the match failed: $error');
    }
  }
}

/// The places of a board, with the cards there.
List<(String, List<CardInstance>)> _placesOf(PlayerBoardState board) => [
  ('leader', [board.leader]),
  ('characters', board.characters),
  ('stage', [?board.stage]),
  ('hand', board.hand),
  ('deck', board.deck),
  ('life', board.life),
  ('trash', board.trash),
];

/// Where a card is that a prompt shows.
const _shown = 'shown';

/// What is wrong with [state], which came from [before] by one action. A match
/// that follows the rules has nothing.
List<(MatchProblemKind, String)> findProblems(
  CardCatalog catalog,
  GameState before,
  GameState state,
) {
  final problems = <(MatchProblemKind, String)>[];
  Map<String, List<String>> places(GameState match) {
    final found = <String, List<String>>{};
    for (final board in [match.p1, match.p2]) {
      for (final (place, cards) in _placesOf(board)) {
        for (final card in cards) {
          (found['${card.cardId} (${card.instanceId})'] ??= []).add(
            '${board.seat.name} $place',
          );
        }
      }
    }
    final looking = switch (match.pendingPrompt) {
      SelectFromRevealedPrompt(:final revealedCards) => revealedCards,
      LifeTriggerPrompt(:final lifeCard) => [lifeCard],
      _ => const <CardInstance>[],
    };
    for (final card in looking) {
      final name = '${card.cardId} (${card.instanceId})';
      // A prompt may show a card that is still where it was.
      found[name] ??= [_shown];
    }
    return found;
  }

  final (old, now) = (places(before), places(state));
  for (final MapEntry(key: card, value: where) in now.entries) {
    if (where.length > 1) {
      problems.add((.cards, '$card is in ${where.join(' and ')}.'));
    }
    if (!old.containsKey(card)) {
      problems.add((.cards, '$card has come from nowhere.'));
    }
  }
  for (final MapEntry(key: card, value: where) in old.entries) {
    // Whoever gives up while looking at cards does not put them back.
    final isLeftOver = state.isGameOver && where.first == _shown;
    if (!now.containsKey(card) && !isLeftOver) {
      problems.add((.cards, '$card is gone from ${where.join()}.'));
    }
  }
  for (final board in [state.p1, state.p2]) {
    final energy = _energyOf(board);
    if (energy != _energyOf(before.boardOf(board.seat))) {
      problems.add((
        .energy,
        '${board.seat.name} has $energy Energy in all, and had '
            '${_energyOf(before.boardOf(board.seat))}.',
      ));
    }
    if (board.activeEnergy < 0 ||
        board.restedEnergy < 0 ||
        board.energyDeck < 0) {
      problems.add((.energy, '${board.seat.name} has less than no Energy.'));
    }
    if (board.characters.length > catalog.rules.maxCharacters) {
      problems.add((
        .board,
        '${board.seat.name} has ${board.characters.length} Characters.',
      ));
    }
  }
  final engine = GameEngine(catalog, writesLog: false);
  if (!state.isGameOver &&
      PlayerSeat.values.every((s) => engine.legalActions(state, s).isEmpty)) {
    problems.add((
      .stuck,
      'Nobody can do anything in the phase ${state.phase.name}.',
    ));
  }
  return problems;
}

int _energyOf(PlayerBoardState board) =>
    board.activeEnergy +
    board.restedEnergy +
    board.energyDeck +
    [
      board.leader,
      ...board.characters,
      ?board.stage,
    ].fold(0, (sum, card) => sum + card.attachedEnergy);

/// Makes a short text from many values, the same in browsers and elsewhere.
class _Checksum {
  static const _prime = 0x7FFFFFFF;
  int _a = 1;
  int _b = 1;

  void add(Object? value) {
    for (final unit in '$value;'.codeUnits) {
      _a = (_a * 31 + unit) % _prime;
      _b = (_b * 257 + unit) % _prime;
    }
  }

  @override
  String toString() => _a.toRadixString(36) + _b.toRadixString(36);
}

/// A short text that is the same for two matches with the same cards in the same
/// places, the same Energy, and the same turn.
String matchChecksum(GameState state) {
  final sum = _Checksum()
    ..add(state.sequence)
    ..add(state.turnNumber)
    ..add(state.phase.name)
    ..add(state.rngState)
    ..add(state.winner?.name);
  for (final board in [state.p1, state.p2]) {
    sum
      ..add(board.activeEnergy)
      ..add(board.restedEnergy)
      ..add(board.energyDeck);
    for (final (place, cards) in _placesOf(board)) {
      sum.add(place);
      for (final card in cards) {
        sum
          ..add(card.instanceId)
          ..add(card.cardId)
          ..add(card.rested ? 1 : 0)
          ..add(card.attachedEnergy);
      }
    }
  }
  return '$sum';
}

/// A short text that changes when a card of [decks] works in another way.
String cardsChecksum(CardCatalog catalog, Iterable<DeckList> decks) {
  final ids = {
    for (final deck in decks) ...[
      deck.leaderId,
      for (final entry in deck.mainDeck) entry.cardId,
    ],
  }.toList()..sort();
  final sum = _Checksum();
  for (final id in ids) {
    sum.add(jsonEncode(catalog[id]?.toJson()));
  }
  return '$sum';
}

/// A short text that is the same for two copies of one replay, also if other
/// checkpoints were set in them.
String replayChecksum(ReplayRecord record) =>
    '${_Checksum()..add(jsonEncode(record.withCheckpoints(const []).toJson()))}';

/// The whole table in words, with hidden cards, and what each player could do.
/// This makes a match log useful without the cards it was played with.
Map<String, Object?> describeTable(CardCatalog catalog, GameState state) {
  final engine = GameEngine(catalog, writesLog: false);
  String name(CardInstance card) => catalog.of(card).nameWithId;
  String inPlay(PlayerSeat seat, CardInstance card) =>
      '${name(card)} [${card.instanceId}], '
      '${state.effectivePower(seat, card, catalog)} power, '
      '${card.rested ? 'rested' : 'active'}, '
      '${card.attachedEnergy} Energy';
  Map<String, Object?> side(PlayerBoardState board) => {
    'leader': inPlay(board.seat, board.leader),
    'characters': [
      for (final card in board.characters) inPlay(board.seat, card),
    ],
    if (board.stage case final stage?) 'stage': inPlay(board.seat, stage),
    'energy':
        '${board.activeEnergy} active, ${board.restedEnergy} rested, '
        '${board.energyDeck} in its deck',
    'hand': [
      for (final card in board.hand) '${name(card)} [${card.instanceId}]',
    ],
    'life': [for (final card in board.life) name(card)],
    'trash': [for (final card in board.trash) name(card)],
    'deck': board.deck.length,
    'options': [
      for (final action in engine.legalActions(state, board.seat))
        action.toJson(),
    ],
  };
  return {
    'turn': state.turnNumber,
    'turnOf': state.activePlayer.name,
    'phase': state.phase.name,
    'battle': ?state.battle?.toJson(),
    'prompt': ?state.pendingPrompt?.toJson(),
    for (final board in [state.p1, state.p2]) board.seat.name: side(board),
  };
}
