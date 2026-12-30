import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

/// Plays what `record_matches.dart` wrote through the library that
/// `rust/corsair_engine` builds with the feature `ffi`, called the way an app
/// or a server would call it, and says whether every step came out as in
/// Dart. See `rust/corsair_engine/PARITY.md`.
///
///     dart run tool/native_check.dart <library> <matches.jsonl>
///
/// The exit code is 1 if anything differs.
void main(List<String> args) {
  final library = _Library(DynamicLibrary.open(args[0]));
  final lines = File(args[1]).readAsLinesSync();
  final head = _map(jsonDecode(lines.first));
  final writesLog = head['writesLog'] == true;
  final plan = head['plan'] == null ? null : _map(head['plan']);
  final catalog = library.catalog(jsonEncode(head['catalog']));
  if (catalog == nullptr) {
    stdout.writeln('The library could not read the cards.');
    exit(1);
  }

  var matches = 0;
  var steps = 0;
  var same = 0;
  var decided = 0;
  var refused = 0;
  String? first;
  Pointer<Void>? game;
  Pointer<Void>? bot;
  void differs(String why) {
    first ??= 'match $matches, step $steps: $why';
    if (game case final old?) {
      library.matchFree(old);
    }
    game = null;
  }

  for (final text in lines.skip(1)) {
    final line = _map(jsonDecode(text));
    if (line.containsKey('deckCheck')) {
      continue;
    }
    if (line.containsKey('match')) {
      if (game case final old?) {
        library.matchFree(old);
      }
      if (bot case final old?) {
        library.botFree(old);
      }
      game = null;
      bot = null;
      matches++;
      final (made, answer) = library.matchNew(
        catalog,
        jsonEncode({
          'matchId': 'm${line['match']}',
          'p1Deck': line['p1Deck'],
          'p2Deck': line['p2Deck'],
          'seed': line['seed'],
          'terms': line['terms'],
        }),
        writesLog: writesLog,
      );
      if (made == null) {
        differs('the match was refused: $answer');
        continue;
      }
      game = made;
      if (!_same(library.state(made), line['state'])) {
        differs('the first state');
        continue;
      }
      if (line['networks'] case final networks? when plan != null) {
        Map<String, Object?> layout(Object? of) => {
          'cards': _map(of)['cards'],
          'first': _map(of)['first'],
          'second': _map(of)['second'],
        };
        Float32List values(Object? of) =>
            base64.decode(_map(of)['values']! as String).buffer.asFloat32List();
        final judge = _map(networks)['judge'];
        bot = library.bot(
          catalog,
          jsonEncode({
            'moves': layout(_map(networks)['moves']),
            'judge': judge == null ? null : layout(judge),
            'guesses': plan['guesses'],
            'depth': plan['moves'],
          }),
          values(_map(networks)['moves']),
          judge == null ? null : values(judge),
        );
        if (bot == nullptr) {
          bot = null;
          differs('the bot, which the library could not make');
        }
      }
      continue;
    }
    final now = game;
    if (now == null) {
      continue;
    }
    steps++;
    final seat = line['seat'] == 'p1' ? 0 : 1;
    if (line['legal'] case final legal?) {
      if (!_same(library.legal(now, seat), legal)) {
        differs('the moves that are offered');
        continue;
      }
    }
    if (line['plan'] case final planned?) {
      if (bot case final thinker?) {
        final found = _map(library.decide(thinker, now, seat));
        if (!_same(found['moves'], _map(planned)['moves']) ||
            !_same(found['scores'], _map(planned)['scores']) ||
            !_same(found['chances'], _map(planned)['chances'])) {
          differs('what the bot decided');
          continue;
        }
        decided++;
      } else {
        // `--networks` or `--weights` of the recorder writes what it needs.
        differs('a decision of the bot, which has no bot to compare with');
        continue;
      }
    }
    for (final wrong in (line['wrong'] as List<Object?>?) ?? const []) {
      final tried = _map(wrong);
      // On a copy, because some of them are allowed after all.
      final copy = library.matchCopy(now);
      final answer = library.apply(
        copy,
        tried['seat'] == 'p1' ? 0 : 1,
        jsonEncode(tried['action']),
      );
      final isSame = tried.containsKey('code')
          ? _same(answer, {'code': tried['code'], 'message': tried['message']})
          : answer == null && _same(library.state(copy), tried['state']);
      library.matchFree(copy);
      if (!isSame) {
        differs('a move that Dart tried beside the real one: $answer');
        break;
      }
      refused++;
    }
    if (game == null) {
      continue;
    }
    if (library.apply(now, seat, jsonEncode(line['action'])) case final why?) {
      differs('the move was refused: $why');
      continue;
    }
    if (!_same(library.state(now), line['state'])) {
      differs('the state after the move');
      continue;
    }
    same++;
  }
  stdout
    ..writeln('library: ${args[0]} (interface ${library.abi()})')
    ..writeln('matches: $matches')
    ..writeln('steps the same: $same of $steps')
    ..writeln('moves beside the real ones that came out the same: $refused')
    ..writeln('decisions of the bot that were the same: $decided');
  if (first case final why?) {
    stdout.writeln('first difference: $why');
  }
  exit(same == steps && matches > 0 && first == null ? 0 : 1);
}

Map<String, Object?> _map(Object? json) => (json! as Map).cast();

/// Whether two JSON values say the same, whatever the order of their keys.
/// A key with `null` is the same as none.
bool _same(Object? a, Object? b) => switch ((a, b)) {
  (final Map<Object?, Object?> a, final Map<Object?, Object?> b) => {
    ...a.keys,
    ...b.keys,
  }.every((key) => _same(a[key], b[key])),
  (final List<Object?> a, final List<Object?> b) =>
    a.length == b.length &&
        Iterable<int>.generate(a.length).every((i) => _same(a[i], b[i])),
  (final num a, final num b) => a == b,
  _ => a == b,
};

typedef _Answer = Pointer<Uint8> Function(Pointer<Void>, int);
typedef _AnswerC = Pointer<Uint8> Function(Pointer<Void>, Uint32);

class _Library(DynamicLibrary library) {
  final int Function() abi = library
      .lookupFunction<Uint32 Function(), int Function()>('corsair_abi');
  final _alloc = library
      .lookupFunction<
        Pointer<Uint8> Function(IntPtr),
        Pointer<Uint8> Function(int)
      >('corsair_alloc');
  final _free = library
      .lookupFunction<
        Void Function(Pointer<Uint8>, IntPtr),
        void Function(Pointer<Uint8>, int)
      >('corsair_free');
  final _answerFree = library
      .lookupFunction<
        Void Function(Pointer<Uint8>),
        void Function(Pointer<Uint8>)
      >('corsair_answer_free');
  final _catalogNew = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Uint8>, IntPtr),
        Pointer<Void> Function(Pointer<Uint8>, int)
      >('corsair_catalog_new');
  final _matchNew = library
      .lookupFunction<
        Pointer<Uint8> Function(
          Pointer<Void>,
          Pointer<Uint8>,
          IntPtr,
          Uint32,
          Pointer<Pointer<Void>>,
        ),
        Pointer<Uint8> Function(
          Pointer<Void>,
          Pointer<Uint8>,
          int,
          int,
          Pointer<Pointer<Void>>,
        )
      >('corsair_match_new');
  final Pointer<Void> Function(Pointer<Void>) matchCopy = library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('corsair_match_copy');
  final void Function(Pointer<Void>) matchFree = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('corsair_match_free');
  final _apply = library
      .lookupFunction<
        Pointer<Uint8> Function(Pointer<Void>, Uint32, Pointer<Uint8>, IntPtr),
        Pointer<Uint8> Function(Pointer<Void>, int, Pointer<Uint8>, int)
      >('corsair_match_apply');
  final _legal = library.lookupFunction<_AnswerC, _Answer>(
    'corsair_match_legal',
  );
  final _state = library
      .lookupFunction<
        Pointer<Uint8> Function(Pointer<Void>),
        Pointer<Uint8> Function(Pointer<Void>)
      >('corsair_match_state');
  final _botNew = library
      .lookupFunction<
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Uint8>,
          IntPtr,
          Pointer<Float>,
          IntPtr,
          Pointer<Float>,
          IntPtr,
        ),
        Pointer<Void> Function(
          Pointer<Void>,
          Pointer<Uint8>,
          int,
          Pointer<Float>,
          int,
          Pointer<Float>,
          int,
        )
      >('corsair_bot_new');
  final void Function(Pointer<Void>) botFree = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('corsair_bot_free');
  final _decide = library
      .lookupFunction<
        Pointer<Uint8> Function(Pointer<Void>, Pointer<Void>, Uint32),
        Pointer<Uint8> Function(Pointer<Void>, Pointer<Void>, int)
      >('corsair_bot_decide');

  /// Calls [call] with [text] in memory of the library.
  T _with<T>(String text, T Function(Pointer<Uint8> at, int length) call) {
    final bytes = utf8.encode(text);
    final at = _alloc(bytes.length);
    at.asTypedList(bytes.length).setAll(0, bytes);
    try {
      return call(at, bytes.length);
    } finally {
      _free(at, bytes.length);
    }
  }

  /// What an answer says: its `ok`, or its `error` as the second.
  (Object?, Object?) _read(Pointer<Uint8> answer) {
    final length = answer.cast<Uint32>().value;
    final json = _map(
      jsonDecode(utf8.decode((answer + 4).asTypedList(length))),
    );
    _answerFree(answer);
    return (json['ok'], json['error']);
  }

  Pointer<Void> catalog(String json) => _with(json, _catalogNew);

  (Pointer<Void>?, Object?) matchNew(
    Pointer<Void> catalog,
    String json, {
    required bool writesLog,
  }) {
    final game = _alloc(sizeOf<Pointer<Void>>()).cast<Pointer<Void>>();
    try {
      final (_, error) = _read(
        _with(
          json,
          (at, length) =>
              _matchNew(catalog, at, length, writesLog ? 1 : 0, game),
        ),
      );
      return (error == null ? game.value : null, error);
    } finally {
      _free(game.cast(), sizeOf<Pointer<Void>>());
    }
  }

  /// Why the move is refused, or `null` if it was made.
  Object? apply(Pointer<Void> game, int seat, String action) =>
      _read(_with(action, (at, length) => _apply(game, seat, at, length))).$2;

  Object? legal(Pointer<Void> game, int seat) => _read(_legal(game, seat)).$1;

  Object? state(Pointer<Void> game) => _read(_state(game)).$1;

  Pointer<Void> bot(
    Pointer<Void> catalog,
    String json,
    Float32List moves,
    Float32List? judge,
  ) {
    Pointer<Float> copy(Float32List values) {
      final at = _alloc(values.lengthInBytes).cast<Float>();
      at.asTypedList(values.length).setAll(0, values);
      return at;
    }

    final movesAt = copy(moves);
    final judgeAt = judge == null ? nullptr : copy(judge);
    try {
      return _with(
        json,
        (at, length) => _botNew(
          catalog,
          at,
          length,
          movesAt,
          moves.length,
          judgeAt,
          judge?.length ?? 0,
        ),
      );
    } finally {
      _free(movesAt.cast(), moves.lengthInBytes);
      if (judge != null) {
        _free(judgeAt.cast(), judge.lengthInBytes);
      }
    }
  }

  Object? decide(Pointer<Void> bot, Pointer<Void> game, int seat) =>
      _read(_decide(bot, game, seat)).$1;
}
