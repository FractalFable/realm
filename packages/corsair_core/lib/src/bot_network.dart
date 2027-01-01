import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'ability.dart';
import 'card_catalog.dart';
import 'card_facts.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'json_fields.dart';
import 'match_rules.dart';
import 'packed_numbers.dart';
import 'planning_bot.dart';
import 'rng.dart';

/// A small neural network that knows single cards. It tells how likely a player
/// wins, and which moves look good. It learns outside of this package.
///
/// It adds up one row of numbers for each card that lies somewhere, and mixes
/// the sums in two layers. A move gets a score from the rows of what it is
/// about, and from how these work together. Cards that it has never seen count only through what
/// [PositionFeature] says about them.
class BotNetwork {
  BotNetwork._(this.cards, this._values, this.layout, [this._packed])
    : _placeOf = {for (final (i, id) in cards.indexed) id: i};

  factory BotNetwork._empty(List<String> cards, int first, int second) {
    final layout = NetworkLayout(cards.length, first: first, second: second);
    return BotNetwork._(cards, Float32List(layout.length), layout);
  }

  /// One that uses [values] itself, which has to fit [cards] and the sizes of
  /// both layers.
  factory BotNetwork.of(
    List<String> cards,
    Float32List values, {
    int first = 48,
    int second = 32,
  }) {
    final layout = NetworkLayout(cards.length, first: first, second: second);
    if (values.length != layout.length) {
      throw ArgumentError.value(values.length, 'values', 'must fit the cards.');
    }
    return BotNetwork._(cards, values, layout);
  }

  /// One that knows nothing yet, but plays like the simple bot, because that is
  /// the best start.
  factory BotNetwork.untrained(
    Iterable<String> cards, {
    int seed = 1,
    int first = 48,
    int second = 32,
  }) {
    final ids = {...cards}.toList()..sort();
    final network = BotNetwork._empty(ids, first, second);
    final NetworkLayout(:hiddenAt, :valueAt, :mixAt, :topAt) = network.layout;
    var rng = SeededRng(seed);
    void fill(int from, int to, double size) {
      for (var i = from; i < to; i++) {
        final (random, next) = rng.nextUint32();
        rng = next;
        network.values[i] = (random / 0x80000000 - 1) * size;
      }
    }

    fill(0, hiddenAt, .1);
    fill(hiddenAt, valueAt, .2);
    fill(mixAt, topAt, .1);
    network.values[network.layout.moveRow(MoveFeature.usual.index) + second] =
        1;
    return network;
  }

  /// Reads what [toJson] wrote.
  factory BotNetwork.fromJson(Object? json) {
    final fields = JsonFields(json, 'the network of the bot');
    final version = fields.number('version');
    final had = switch (version) {
      1 => _firstShape,
      2 => _secondShape,
      3 => _thirdShape,
      _version => _shape,
      _ => fields.refuse('version', 'is for another version of the app.'),
    };
    final cards = fields.texts('cards');
    if ({...cards}.length != cards.length) {
      fields.refuse('cards', 'has a card twice.');
    }
    final layers = fields.list('layers');
    if (layers.isNotEmpty &&
        (layers.length != 2 ||
            layers.any((size) => size is! int || size < 1 || size > 1024))) {
      fields.refuse('layers', 'must be the sizes of both layers.');
    }
    final [first, second] = layers.isEmpty ? [48, 32] : layers.cast<int>();
    final layout = NetworkLayout(cards.length, first: first, second: second);
    final sizes = fields.list('sizes');
    if (fields.has('rows')) {
      if (version < _firstPacked) {
        fields.refuse('rows', 'did not exist in this version.');
      }
      return _readPacked(fields, cards, layout, had, sizes);
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(fields.text('values'));
    } on FormatException {
      fields.refuse('values', 'is damaged.');
    }
    fields.done();
    final parts = layout.partsOf(had);
    final length = parts.last.$2;
    if (bytes.length != length * 2 ||
        sizes.length != parts.length ||
        sizes.any((size) => size is! num || !size.isFinite || size <= 0)) {
      fields.refuse('values', 'does not fit its cards.');
    }
    final data = ByteData.sublistView(bytes);
    final values = Float32List(length);
    for (final (part, (from, to)) in parts.indexed) {
      final size = (sizes[part]! as num).toDouble();
      for (var i = from; i < to; i++) {
        values[i] = data.getInt16(i * 2, Endian.little) * size;
      }
    }
    return BotNetwork._(
      cards,
      version == _version ? values : _grown(values, cards, layout, had),
      layout,
    );
  }

  /// What [packed] wrote.
  static BotNetwork _readPacked(
    JsonFields fields,
    List<String> cards,
    NetworkLayout layout,
    NetworkShape had,
    List<Object?> sizes,
  ) {
    final PackedNumbers packed;
    try {
      packed = PackedNumbers.read(
        parts: layout.partsOf(had),
        widths: layout.rowWidths,
        steps: [
          for (final size in sizes)
            if (size is num && size.isFinite && size > 0)
              size.toDouble()
            else
              fields.refuse('sizes', 'must be positive numbers.'),
        ],
        plain: fields.text('values'),
        rowSteps: fields.text('rowSizes'),
        // Empty if the training touched none of them.
        rows: fields.optionalText('rows') ?? '',
      );
    } on FormatException {
      fields.refuse('rows', 'does not fit its cards.');
    }
    fields.done();
    return had == _shape
        ? BotNetwork._(cards, null, layout, packed)
        : BotNetwork._(
            cards,
            _grown(packed.whole(), cards, layout, had),
            layout,
          );
  }

  /// Goes up when the numbers mean something else than before.
  static const _version = 4;
  static const _firstPacked = 4;

  /// How many inputs of each kind there are, and how many older versions had.
  static final NetworkShape _shape = (
    zones: CardZone.values.length,
    situations: SituationFeature.values.length,
    moves: MoveFeature.values.length,
    roles: CardRole.values.length,
    mixes: true,
  );
  static const NetworkShape _firstShape = (
    zones: 15,
    situations: 18,
    moves: 68,
    roles: 15,
    mixes: false,
  );
  static const NetworkShape _secondShape = (
    zones: 16,
    situations: 23,
    moves: 77,
    roles: 15,
    mixes: false,
  );
  static const NetworkShape _thirdShape = (
    zones: 16,
    situations: 23,
    moves: 81,
    roles: 19,
    mixes: true,
  );

  /// The cards that it knows, by ID, and facts by [nameOfFact]. Some may be
  /// missing in a card pack, which does no harm.
  final List<String> cards;

  /// All its numbers, in the order of [layout]. The trainer changes them, but not
  /// those of a [packed] one.
  Float32List get values => _values ??= _packed!.whole().asUnmodifiableView();
  Float32List? _values;
  final PackedNumbers? _packed;

  /// Whether all [values] are in the memory as they are.
  @visibleForTesting
  bool get isUnpacked => _values != null;
  final NetworkLayout layout;
  final Map<String, int> _placeOf;

  /// How [cards] calls one of the [factsOf] a card. A network that knows them
  /// can tell something about cards that it has never seen.
  static String nameOfFact(String fact) => '#$fact';

  /// Where [cardId] is in [cards], or `null` if it does not know it.
  int? placeOf(String cardId) => _placeOf[cardId];

  /// What an older bot has learned, for a network with more inputs. It plays as
  /// before, because the new ones start with nothing.
  static Float32List _grown(
    Float32List old,
    List<String> ids,
    NetworkLayout to,
    NetworkShape had,
  ) {
    final NetworkLayout(:cards, :first, :second) = to;
    // What mixes the parts of a move has no say yet, but has to start with
    // random numbers to learn.
    final result = Float32List(to.length)
      ..setRange(
        to.mixAt,
        to.topAt,
        BotNetwork.untrained(ids, first: first, second: second).values,
        to.mixAt,
      );
    var from = 0;
    void copy(int at, int count) {
      result.setRange(at, at + count, old, from);
      from += count;
    }

    copy(0, had.zones * cards * first);
    if (had.zones <= CardZone.waiting.index) {
      result.setRange(
        to.cardRow(.waiting, 0),
        to.cardRow(.waiting, 0) + cards * first,
        old,
        to.cardRow(.play, 0),
      );
    }
    final dense =
        NetworkLayout.dense - SituationFeature.values.length + had.situations;
    copy(to.denseAt, dense * first);
    copy(to.hiddenAt, first * second + second);
    copy(to.valueAt, second + dense);
    copy(to.moveAt, had.moves * (second + 1));
    if (had.moves <= MoveFeature.returnActive.index) {
      // Before, it was like any other choice that is not an own card.
      final like = to.moveRow(MoveFeature.chooseTheirs.index);
      for (final feature in <MoveFeature>[.returnActive, .returnRested]) {
        final row = to.moveRow(feature.index);
        result.setRange(row, row + second + 1, result, like);
      }
    }
    for (var card = 0; card < cards; card++) {
      copy(
        to.moveRow(NetworkLayout.moveCard(.play, card)),
        had.roles * (second + 1),
      );
    }
    if (had.mixes) {
      copy(to.mixAt, had.moves * second);
      for (var card = 0; card < cards; card++) {
        copy(
          to.mixRow(NetworkLayout.moveCard(.play, card)),
          had.roles * second,
        );
      }
      copy(to.topAt, second);
    }
    return result;
  }

  /// The same for a device that only plays, about a quarter of the size in a file
  /// and in the memory. It plays as well, but cannot learn. A row that is still
  /// as in [start], where the training began, was never in use and gets lost.
  BotNetwork packed({BotNetwork? start}) {
    if (start != null &&
        (start.layout.length != layout.length ||
            jsonEncode(start.cards) != jsonEncode(cards))) {
      throw ArgumentError('It did not start like this.');
    }
    // Both may have been written to a file, which rounds them.
    final own = _sizes();
    final theirs = start?._sizes();
    return BotNetwork._(
      cards,
      null,
      layout,
      PackedNumbers.of(
        values,
        parts: layout.parts,
        widths: layout.rowWidths,
        isUnused: (part, from, to) {
          if (start == null) return false;
          final most = .51 * (own[part] + theirs![part]);
          for (var i = from; i < to; i++) {
            if ((values[i] - start.values[i]).abs() > most) return false;
          }
          return true;
        },
      ),
    );
  }

  /// A copy that also knows [more] cards. They start with nothing.
  // realm-allow-unused: the training of the bots uses it.
  BotNetwork knowing(Iterable<String> more) {
    final all = {...cards, ...more}.toList()..sort();
    final NetworkLayout(:first, :second) = layout;
    final result = BotNetwork._empty(all, first, second);
    final to = result.layout;
    void copy(int from, int at, int count) =>
        result.values.setRange(at, at + count, values, from);
    for (final (i, id) in cards.indexed) {
      final j = result._placeOf[id]!;
      for (final zone in CardZone.values) {
        copy(layout.cardRow(zone, i), to.cardRow(zone, j), first);
      }
      for (final role in CardRole.values) {
        copy(
          layout.moveRow(NetworkLayout.moveCard(role, i)),
          to.moveRow(NetworkLayout.moveCard(role, j)),
          second + 1,
        );
        copy(
          layout.mixRow(NetworkLayout.moveCard(role, i)),
          to.mixRow(NetworkLayout.moveCard(role, j)),
          second,
        );
      }
    }
    copy(layout.denseAt, to.denseAt, layout.moveAt - layout.denseAt);
    copy(layout.moveAt, to.moveAt, MoveFeature.values.length * (second + 1));
    copy(layout.mixAt, to.mixAt, MoveFeature.values.length * second);
    copy(layout.topAt, to.topAt, second);
    return result;
  }

  /// A copy with bigger layers, which plays the same until it learns more.
  // realm-allow-unused: the training of the bots uses it.
  BotNetwork widened({required int first, required int second}) {
    final NetworkLayout(first: oldFirst, second: oldSecond) = layout;
    if (first < oldFirst || second < oldSecond) {
      throw ArgumentError('A network can only get wider.');
    }
    // What the new sums collect is random, and what they say is nothing yet.
    final result = BotNetwork.untrained(cards, first: first, second: second);
    final to = result.layout;
    final numbers = result.values..fillRange(to.valueAt, to.mixAt, 0);
    void copy(int from, int at, int count) =>
        numbers.setRange(at, at + count, values, from);
    for (var row = 0; row < layout.hiddenAt ~/ oldFirst; row++) {
      copy(row * oldFirst, row * first, oldFirst);
    }
    for (var i = 0; i < first; i++) {
      final at = to.hiddenAt + i * second;
      if (i < oldFirst) {
        copy(layout.hiddenAt + i * oldSecond, at, oldSecond);
      } else {
        numbers.fillRange(at, at + oldSecond, 0);
      }
    }
    copy(
      layout.hiddenAt + oldFirst * oldSecond,
      to.hiddenAt + first * second,
      oldSecond,
    );
    copy(layout.valueAt, to.valueAt, oldSecond);
    copy(layout.valueAt + oldSecond, to.valueAt + second, NetworkLayout.dense);
    for (var move = 0; move < to.moves; move++) {
      copy(layout.moveRow(move), to.moveRow(move), oldSecond);
      copy(layout.moveRow(move) + oldSecond, to.moveRow(move) + second, 1);
      copy(layout.mixRow(move), to.mixRow(move), oldSecond);
    }
    copy(layout.topAt, to.topAt, oldSecond);
    return result;
  }

  /// The same network for matches with the cards [ids] only. Each of them has
  /// all that is known about its facts in its own rows, which saves time.
  BotNetwork forCards(CardCatalog catalog, Iterable<String> ids) {
    final NetworkLayout(:first, :second) = layout;
    final all = {...ids}.toList()..sort();
    final result = BotNetwork._empty(all, first, second);
    final to = result.layout;
    final numbers = result.values;
    void add(int from, int at, int count) {
      if (_packed case final packed?) {
        packed.addTo(numbers, from, at, count);
        return;
      }
      for (var i = 0; i < count; i++) {
        numbers[at + i] += values[from + i];
      }
    }

    for (final (j, id) in all.indexed) {
      for (final i in placesOf(catalog, id)) {
        for (final zone in CardZone.values) {
          add(layout.cardRow(zone, i), to.cardRow(zone, j), first);
        }
        add(
          layout.moveRow(NetworkLayout.moveCard(.play, i)),
          to.moveRow(NetworkLayout.moveCard(.play, j)),
          CardRole.values.length * (second + 1),
        );
        add(
          layout.mixRow(NetworkLayout.moveCard(.play, i)),
          to.mixRow(NetworkLayout.moveCard(.play, j)),
          CardRole.values.length * second,
        );
      }
    }
    add(layout.mixAt, to.mixAt, MoveFeature.values.length * second);
    add(layout.topAt, to.topAt, second);
    add(layout.denseAt, to.denseAt, layout.moveAt - layout.denseAt);
    add(layout.moveAt, to.moveAt, MoveFeature.values.length * (second + 1));
    return result;
  }

  /// Where [cardId] and its facts are in [cards].
  List<int> placesOf(CardCatalog catalog, String cardId) => [
    ?_placeOf[cardId],
    if (catalog[cardId] case final card? when knowsFacts)
      for (final fact in factsOf(card)) ?_placeOf[nameOfFact(fact)],
  ];

  late final bool knowsFacts = cards.any((card) => card.startsWith('#'));

  /// Whether it has to be used through [forCards], because it knows facts, or
  /// because the whole of it would take a lot of memory.
  bool get needsCards => knowsFacts || _packed != null;

  /// The same numbers in a list of its own.
  BotNetwork copy() =>
      BotNetwork._(cards, Float32List.fromList(values), layout);

  /// Keeps 16 bits of each number, so a bot of 250 cards needs about 800 KB.
  ///
  /// Throws a [StateError] if a training went so wrong that a number is not
  /// finite.
  Map<String, Object?> toJson() {
    if (_packed != null) {
      return (jsonDecode(jsonPieces.join()) as Map).cast();
    }
    final sizes = _sizes();
    return {
      ..._head(sizes),
      'values': base64Encode(_encoded(sizes, 0, layout.length)),
    };
  }

  /// [toJson] as text. See [CardCatalog.jsonPieces].
  Iterable<String> get jsonPieces sync* {
    if (_packed case final packed?) {
      final head = jsonEncode(_head(null));
      yield '${head.substring(0, head.length - 1)},';
      yield* packed.pieces;
      yield '}';
      return;
    }
    final sizes = _sizes();
    final head = jsonEncode(_head(sizes));
    yield '${head.substring(0, head.length - 1)},"values":"';
    // Only whole groups of 3 bytes can be joined as Base64.
    const most = 30000;
    for (var from = 0; from < layout.length; from += most) {
      final to = math.min(from + most, layout.length);
      yield base64Encode(_encoded(sizes, from, to));
    }
    yield '"}';
  }

  Map<String, Object?> _head(List<double>? sizes) => {
    'version': _version,
    'cards': cards,
    if (layout.first != 48 || layout.second != 32)
      'layers': [layout.first, layout.second],
    'sizes': ?sizes,
  };

  /// What one step is worth in each part of [values].
  List<double> _sizes() {
    final sizes = <double>[];
    for (final (from, to) in layout.parts) {
      var most = 1e-9;
      for (var i = from; i < to; i++) {
        if (!values[i].isFinite) {
          throw StateError('Number $i of the network is ${values[i]}.');
        }
        most = math.max(most, values[i].abs());
      }
      sizes.add(most / 32767);
    }
    return sizes;
  }

  /// The [values] from [start] up to [end], in steps of [sizes].
  Uint8List _encoded(List<double> sizes, int start, int end) {
    final data = ByteData((end - start) * 2);
    for (final (part, (from, to)) in layout.parts.indexed) {
      final size = sizes[part];
      final last = math.min(to, end);
      for (var i = math.max(from, start); i < last; i++) {
        data.setInt16(
          (i - start) * 2,
          (values[i] / size).round(),
          Endian.little,
        );
      }
    }
    return data.buffer.asUint8List();
  }
}

/// How many inputs of each kind a [BotNetwork] has.
typedef NetworkShape = ({
  int zones,
  int situations,
  int moves,
  int roles,

  /// Whether it looks at how the parts of a move work together.
  bool mixes,
});

/// Where the numbers of a [BotNetwork] with [cards] cards are.
class const NetworkLayout(
  final int cards, {

  /// Sums in the first and in the second layer.
  final int first = 48,
  final int second = 32,
}) {
  /// What the player whose view it is has, what the other one has, and what is
  /// going on.
  static final int dense =
      2 * PositionFeature.values.length + SituationFeature.values.length;

  int get denseAt => CardZone.values.length * cards * first;
  int get hiddenAt => denseAt + dense * first;

  /// After the second layer and what it adds to each sum.
  int get valueAt => hiddenAt + first * second + second;

  /// After the value of each second sum and of each dense number.
  int get moveAt => valueAt + second + dense;

  /// What a move can be about.
  int get moves => MoveFeature.values.length + CardRole.values.length * cards;

  /// After the score of each second sum for each of [moves], and what it is
  /// worth by itself.
  int get mixAt => moveAt + moves * (second + 1);

  /// After what each of [moves] adds to each second sum, for this move only.
  int get topAt => mixAt + moves * second;

  /// After what each of these sums is worth.
  int get length => topAt + second;

  /// Ranges of numbers that are about the same size.
  List<(int, int)> get parts => [
    (0, denseAt),
    (denseAt, hiddenAt),
    (hiddenAt, valueAt),
    (valueAt, moveAt),
    (moveAt, mixAt),
    (mixAt, topAt),
    (topAt, length),
  ];

  /// [parts] of a network that had only as many inputs as [shape].
  List<(int, int)> partsOf(NetworkShape shape) {
    final inputs = dense - SituationFeature.values.length + shape.situations;
    var at = 0;
    return [
      for (final count in [
        shape.zones * cards * first,
        inputs * first,
        first * second + second,
        second + inputs,
        (shape.moves + shape.roles * cards) * (second + 1),
        if (shape.mixes) ...[
          (shape.moves + shape.roles * cards) * second,
          second,
        ],
      ])
        (at, at += count),
    ];
  }

  /// How long a row is in each of [parts] that has one for each card, or `null`
  /// for the others.
  List<int?> get rowWidths => [
    first,
    null,
    null,
    null,
    second + 1,
    second,
    null,
  ];

  int cardRow(CardZone zone, int card) => (zone.index * cards + card) * first;
  int moveRow(int feature) => moveAt + feature * (second + 1);
  int mixRow(int feature) => mixAt + feature * second;

  /// Which row a move has because it is about the card at [card].
  static int moveCard(CardRole role, int card) =>
      MoveFeature.values.length + card * CardRole.values.length + role.index;
}

/// Where a card can lie, for the player whose view it is.
enum CardZone {
  leader,
  hand,
  play,
  rested,
  stage,
  trash,
  theirLeader,

  /// Only when the network judges a whole table, with guessed cards.
  theirHand,
  theirPlay,
  theirRested,
  theirStage,
  theirTrash,

  /// The card that asks for a choice, and the two in a battle.
  asking,
  attacking,
  attacked,

  /// An own Character that came into play this turn and cannot attack yet.
  waiting,

  /// A card in the opponent's hand that they have shown.
  theirShown,
}

/// What a move can do with a card.
enum CardRole {
  play,
  activate,
  attackWith,
  attackLeaderWith,
  attack,
  attach,
  block,
  counter,
  chooseOwn,
  chooseTheirs,
  take,

  /// The card that asks.
  use,
  refuse,
  top,
  bottom,

  /// The card whose second, third, or later option it is.
  option2,
  option3,
  option4,

  /// The one that gets some of what an ability gives, when it asks how many.
  gets,
}

/// What is going on besides what [PositionFeature] says.
enum SituationFeature {
  always,
  ownTurn,
  goesFirst,
  turn,
  activeEnergy,
  theirActiveEnergy,
  theirHand,

  /// Cards that can still attack, and Energy on them.
  readyAttackers,
  attachedEnergy,
  inBattle,
  defending,
  leaderIsAttacked,

  /// How far the attack is ahead, in thousands.
  lead,
  choosesTargets,
  choosesCard,
  confirms,
  firstHand,
  lifeTrigger,

  /// Energy that can pay for "return Energy", or come back.
  restedEnergy,
  energyDeck,
  theirEnergyDeck,

  /// Own abilities that can still be used this turn.
  leaderAbility,
  abilities,

  /// What the opponent has shown of their hand: how many cards, and what they
  /// add as Counters.
  theirShown,
  theirShownCounter,

  /// The attacks on the Leader that can still come this turn, by how far each
  /// one is ahead, in steps of 1000. The last ones are 5000 and more.
  comingBehind,
  coming0,
  coming1,
  coming2,
  coming3,
  coming4,
  coming5,
}

/// What a move is, apart from its cards.
enum MoveFeature {
  /// What the simple bot would do.
  usual,
  goFirst,
  goSecond,
  keepHand,
  newHand,
  attach,
  attachToLeader,
  attachToRested,
  playCharacter,
  playEvent,
  playStage,
  replaceCharacter,
  playCost,
  energyLeft,
  activate,
  attackLeader,
  attackCharacter,
  attackerIsLeader,
  noBlock,
  block,
  counterCard,
  counterEvent,
  counterAmount,
  passCounter,
  useTrigger,
  leaveTrigger,
  chooseOwn,
  chooseTheirs,
  chooseNothing,
  take,
  takeNothing,
  use,
  refuse,
  option1,
  option2,
  option3,
  option4,
  endTurn,
  endTurnWithEnergy,
  endTurnWithAttackers,

  /// How far an attack is ahead, in steps of 1000. The last ones are 5000 and
  /// more.
  leaderBehind,
  leader0,
  leader1,
  leader2,
  leader3,
  leader4,
  leader5,
  characterBehind,
  character0,
  character1,
  character2,
  character3,
  character4,
  character5,

  /// The same after Energy was attached.
  attachedBehind,
  attached0,
  attached1,
  attached2,
  attached3,
  attached4,
  attached5,

  /// The same after a block or a Counter, or without one.
  defenseHolds,
  defense0,
  defense1,
  defense2,
  defense3,
  defense4,
  defense5,

  /// An own card that is chosen while it can still attack or fights right now,
  /// or while it can do neither.
  chosenFights,
  chosenIdle,
  chosenPower,

  /// A card of the opponent that is chosen.
  chosenRested,
  chosenTheirPower,

  /// What an Event adds as a Counter, and whether that stops the attack.
  eventAmount,
  eventStops,
  activateLeader,

  /// How much Energy an ability of the Leader could bring back.
  activateWithEnergyDeck,

  /// Which Energy goes back to the Energy deck.
  returnActive,
  returnRested,
  option5,

  /// How many of something it takes, when an ability lets it choose that.
  howMany,
}

/// What a [BotNetwork] sees of one moment, in lists that are used again for the
/// next one.
class NetworkInput {
  NetworkInput(this.network, this.catalog);

  final BotNetwork network;
  final CardCatalog catalog;

  /// The first [rowCount] are where the rows of cards start.
  Int32List rows = Int32List(256);
  int rowCount = 0;
  final Float64List dense = Float64List(NetworkLayout.dense);

  /// The features of move `i` are from `moveStarts[i]` to `moveStarts[i + 1]`.
  final List<int> moveStarts = [];
  final List<int> moveFeatures = [];
  final List<double> moveAmounts = [];

  int get moveCount => moveStarts.length - 1;

  /// About how big each [PositionFeature] gets, to bring all to the same size.
  static final List<double> _sizes = [
    for (final feature in PositionFeature.values)
      switch (feature) {
        .lifeTimesHand => 15,
        .cost || .power || .energy || .trash => 10,
        .powerTimesEnergy => 10,
        .hand || .counter || .playable || .playableCost => 5,
        .leaderPower || .hits || .deckOut => 5,
        .characters || .attackers || .lifeTimesEnergy => 3,
        .strongCharacters || .dearCharacters || .rested => 2,
        _ => 1,
      },
  ];

  /// What depends on cards that the other player hides.
  static const _hidden = <PositionFeature>[
    .counter,
    .playable,
    .playableCost,
    .danger,
  ];

  /// Reads [state] as [seat] sees it, or with all cards if [seesAll].
  void readState(GameState state, PlayerSeat seat, {required bool seesAll}) {
    rowCount = 0;
    final own = state.boardOf(seat);
    final other = state.boardOf(seat.opponent);
    _addCard(.leader, own.leader.cardId);
    _addCard(.theirLeader, other.leader.cardId);
    _addCards(.hand, own.hand);
    if (seesAll) {
      _addCards(.theirHand, other.hand);
    } else {
      for (final id in other.shownInHand) {
        _addCard(.theirShown, id);
      }
    }
    for (final card in own.characters) {
      _addCard(
        card.rested
            ? .rested
            : state.activePlayer == seat && state.waitsToAttack(card, catalog)
            ? .waiting
            : .play,
        card.cardId,
      );
    }
    for (final card in other.characters) {
      _addCard(card.rested ? .theirRested : .theirPlay, card.cardId);
    }
    if (own.stage case final stage?) {
      _addCard(.stage, stage.cardId);
    }
    if (other.stage case final stage?) {
      _addCard(.theirStage, stage.cardId);
    }
    _addCards(.trash, own.trash);
    _addCards(.theirTrash, other.trash);

    final count = PositionFeature.values.length;
    final mine = PositionFeature.of(state, seat, catalog);
    final theirs = PositionFeature.of(state, seat.opponent, catalog);
    for (var i = 0; i < count; i++) {
      dense[i] = mine[i] / _sizes[i];
      dense[count + i] = theirs[i] / _sizes[i];
    }
    if (!seesAll) {
      for (final feature in _hidden) {
        dense[count + feature.index] = 0;
      }
    }
    dense.fillRange(2 * count, dense.length, 0);
    void put(SituationFeature feature, num amount) =>
        dense[2 * count + feature.index] = amount.toDouble();
    put(.always, 1);
    put(.ownTurn, state.activePlayer == seat ? 1 : 0);
    put(.goesFirst, state.firstPlayer == seat ? 1 : 0);
    put(.turn, math.min(state.turnNumber, 20) / 10);
    put(.activeEnergy, own.activeEnergy / 5);
    put(.theirActiveEnergy, other.activeEnergy / 5);
    put(.theirHand, other.hand.length / 5);
    if (other.shownInHand.isNotEmpty) {
      put(.theirShown, other.shownInHand.length / 5);
      put(.theirShownCounter, _shownCounter(state, other) / 5000);
    }
    put(.restedEnergy, own.restedEnergy / 5);
    put(.energyDeck, own.energyDeck / 5);
    put(.theirEnergyDeck, other.energyDeck / 5);
    if (state.activePlayer == seat) {
      put(.leaderAbility, _canStillUse(own.leader) ? 1 : 0);
      put(
        .abilities,
        [...own.characters, ?own.stage].where(_canStillUse).length / 3,
      );
    }
    var ready = 0;
    var attached = 0;
    final attacking = state.activePlayer;
    final active = state.boardOf(attacking);
    final defending = state.boardOf(attacking.opponent).leader;
    int? toBeat;
    for (final card in [active.leader, ...active.characters]) {
      attached += card.attachedEnergy;
      if (state.canAttack(card, catalog)) {
        ready++;
        if (!state.canBeAttacked(defending, catalog, attacker: card)) continue;
        toBeat ??= state.effectivePower(attacking.opponent, defending, catalog);
        final lead = state.effectivePower(attacking, card, catalog) - toBeat;
        dense[2 * count +
                SituationFeature.comingBehind.index +
                _stepsTo(lead)] +=
            .5;
      }
    }
    put(.readyAttackers, ready / 3);
    put(.attachedEnergy, attached / 5);
    if (state.battle case final battle?) {
      put(.inBattle, 1);
      put(.defending, battle.defenderSeat == seat ? 1 : 0);
      put(.lead, (_leadOf(state) ?? 0) / 5000);
      if (state.findInPlay(battle.attackerInstanceId) case (_, final card)) {
        _addCard(.attacking, card.cardId);
      }
      if (state.findInPlay(battle.targetInstanceId) case (_, final card)) {
        _addCard(.attacked, card.cardId);
        put(.leaderIsAttacked, catalog.of(card).type == .leader ? 1 : 0);
      }
    }
    switch (state.pendingPrompt) {
      case SelectTargetsPrompt():
        put(.choosesTargets, 1);
      case SelectFromRevealedPrompt() || ArrangeCardsPrompt():
        put(.choosesCard, 1);
      case ConfirmAbilityPrompt() || ChooseOptionPrompt():
        put(.confirms, 1);
      case MulliganPrompt() || ChooseTurnOrderPrompt():
        put(.firstHand, 1);
      case LifeTriggerPrompt():
        put(.lifeTrigger, 1);
      case null:
    }
    if (_askingIn(state) case final id?) {
      _addCard(.asking, id);
    }
  }

  /// What the cards that [board] has shown in its hand add as Counters.
  int _shownCounter(GameState state, PlayerBoardState board) {
    final shown = [...board.shownInHand];
    var counter = 0;
    for (final card in board.hand) {
      if (shown.remove(card.cardId)) {
        counter += state.counterOf(card, catalog);
      }
    }
    return counter;
  }

  /// Whether [card] has an ability for its player's turn that is not used up.
  bool _canStillUse(CardInstance card) => catalog
      .require(card.cardId)
      .abilitiesFor(.activateMain)
      .any((ability) => !card.usedOncePerTurnAbilityIds.contains(ability.id));

  void _addCards(CardZone zone, List<CardInstance> cards) {
    for (final card in cards) {
      _addCard(zone, card.cardId);
    }
  }

  void _addCard(CardZone zone, String cardId) {
    final place = network.placeOf(cardId);
    if (place == null) {
      return;
    }
    if (rowCount == rows.length) {
      rows = Int32List(rowCount * 2)..setRange(0, rowCount, rows);
    }
    rows[rowCount++] = network.layout.cardRow(zone, place);
  }

  int? _leadOf(GameState state, {String? targetId}) {
    final battle = state.battle;
    final attacker = battle == null
        ? null
        : state.findInPlay(battle.attackerInstanceId);
    final target = battle == null
        ? null
        : state.findInPlay(targetId ?? battle.targetInstanceId);
    return attacker == null || target == null
        ? null
        : state.effectivePower(attacker.$1, attacker.$2, catalog) -
              state.effectivePower(target.$1, target.$2, catalog);
  }

  /// The ID of the card whose ability waits for an answer.
  String? _askingIn(GameState state) => switch (state.pendingPrompt) {
    ConfirmAbilityPrompt(:final trigger) => trigger.sourceCardId,
    LifeTriggerPrompt(:final lifeCard) => lifeCard.cardId,
    SelectTargetsPrompt(:final sourceInstanceId) ||
    ChooseOptionPrompt(:final sourceInstanceId) ||
    SelectFromRevealedPrompt(:final sourceInstanceId) ||
    ArrangeCardsPrompt(
      :final sourceInstanceId,
    ) => _openCard(state, sourceInstanceId)?.cardId,
    _ => null,
  };

  /// The card [id], if the player who chooses can see it.
  CardInstance? _openCard(GameState state, String? id) {
    if (id == null) {
      return null;
    }
    CardInstance? among(List<CardInstance> cards) {
      for (var i = 0; i < cards.length; i++) {
        if (cards[i].instanceId == id) {
          return cards[i];
        }
      }
      return null;
    }

    final prompt = state.pendingPrompt;
    final shown = switch (prompt) {
      SelectFromRevealedPrompt(:final revealedCards) => among(revealedCards),
      ArrangeCardsPrompt(:final cards) => among(cards),
      _ => null,
    };
    if (shown != null) {
      return shown;
    }
    for (final seat in PlayerSeat.values) {
      final board = state.boardOf(seat);
      final found =
          among(board.inPlay) ??
          among(board.trash) ??
          (seat == prompt?.player ? among(board.hand) : null) ??
          switch (among(board.life)) {
            final card? when card.faceUp => card,
            _ => null,
          };
      if (found != null) {
        return found;
      }
    }
    return null;
  }

  /// The power that the Event [card] can give to the attacked card.
  int _eventPower(GameState state, CardInstance card) {
    final attacked = state.battle?.targetInstanceId;
    var power = 0;
    for (final ability in catalog.of(card).abilitiesFor(.counter).take(1)) {
      for (final step in ability.effects) {
        if (step is ModifyPowerEffect &&
            step.delta > 0 &&
            step.target.owner != .opponent &&
            attacked != null &&
            state.isChoosable(
              attacked,
              step.target,
              catalog,
              sourceInstanceId: card.instanceId,
            )) {
          power += step.delta;
        }
      }
    }
    return power;
  }

  static MoveFeature _step(MoveFeature behind, int lead) =>
      MoveFeature.values[behind.index + _stepsTo(lead)];

  /// Which of seven inputs stands for [lead]. The first one means behind.
  static int _stepsTo(int lead) => lead < 0 ? 0 : 1 + math.min(5, lead ~/ 1000);

  /// Reads the [moves] that [seat] has in [state]. The simple bot would take
  /// [usual], which is `null` if the network gets no hint.
  void readMoves(
    GameState state,
    PlayerSeat seat,
    List<GameAction> moves,
    GameAction? usual,
  ) {
    moveStarts.clear();
    moveFeatures.clear();
    moveAmounts.clear();
    void add(MoveFeature feature, [double amount = 1]) {
      moveFeatures.add(feature.index);
      moveAmounts.add(amount);
    }

    void about(CardRole role, String? cardId, [double amount = 1]) {
      final place = cardId == null ? null : network.placeOf(cardId);
      if (place != null) {
        moveFeatures.add(NetworkLayout.moveCard(role, place));
        moveAmounts.add(amount);
      }
    }

    final own = state.boardOf(seat);
    final other = state.boardOf(seat.opponent);
    final asking = _askingIn(state);
    CardInstance inHand(String id) {
      for (final card in own.hand) {
        if (card.instanceId == id) {
          return card;
        }
      }
      throw StateError('$id is not in the hand.');
    }

    final lead = state.battle == null ? null : _leadOf(state);
    for (final move in moves) {
      moveStarts.add(moveFeatures.length);
      if (identical(move, usual)) {
        add(.usual);
      }
      switch (move) {
        case ChooseTurnOrderAction(:final goFirst):
          add(goFirst ? .goFirst : .goSecond);
        case MulliganAction(:final keepHand):
          add(keepHand ? .keepHand : .newHand);
        case AttachEnergyAction(:final targetInstanceId, :final amount):
          final (_, card) = state.findInPlay(targetInstanceId)!;
          add(.attach);
          about(.attach, card.cardId);
          if (identical(card, own.leader)) {
            add(.attachToLeader);
          }
          if (!state.canAttack(card, catalog)) {
            add(.attachToRested);
          } else {
            add(
              _step(
                .attachedBehind,
                state.effectivePower(seat, card, catalog) +
                    1000 * amount -
                    state.effectivePower(seat.opponent, other.leader, catalog),
              ),
            );
          }
        case PlayCardAction(
          :final handInstanceId,
          :final trashCharacterInstanceId,
        ):
          final card = inHand(handInstanceId);
          final cost = state.playCost(seat, card, catalog);
          about(.play, card.cardId);
          add(switch (catalog.of(card).type) {
            .event => .playEvent,
            .stage => .playStage,
            _ => .playCharacter,
          });
          add(.playCost, cost / 5);
          add(.energyLeft, (own.activeEnergy - cost) / 5);
          if (trashCharacterInstanceId != null) {
            add(.replaceCharacter);
            about(
              .chooseOwn,
              state.findInPlay(trashCharacterInstanceId)?.$2.cardId,
            );
          }
        case ActivateAbilityAction(:final sourceInstanceId):
          add(.activate);
          about(.activate, state.findInPlay(sourceInstanceId)?.$2.cardId);
          if (sourceInstanceId == own.leader.instanceId) {
            add(.activateLeader);
            add(.activateWithEnergyDeck, own.energyDeck / 5);
          }
        case DeclareAttackAction(
          :final attackerInstanceId,
          :final targetInstanceId,
        ):
          final (_, attacker) = state.findInPlay(attackerInstanceId)!;
          final (_, target) = state.findInPlay(targetInstanceId)!;
          final ahead =
              state.effectivePower(seat, attacker, catalog) -
              state.effectivePower(seat.opponent, target, catalog);
          if (identical(attacker, own.leader)) {
            add(.attackerIsLeader);
          }
          if (identical(target, other.leader)) {
            add(.attackLeader);
            add(_step(.leaderBehind, ahead));
            about(.attackLeaderWith, attacker.cardId);
          } else {
            add(.attackCharacter);
            add(_step(.characterBehind, ahead));
            about(.attackWith, attacker.cardId);
            about(.attack, target.cardId);
          }
        case DeclareBlockerAction(blockerInstanceId: null):
          add(.noBlock);
          add(_step(.defenseHolds, lead ?? 0));
        case DeclareBlockerAction(:final blockerInstanceId?):
          add(.block);
          add(
            _step(
              .defenseHolds,
              _leadOf(state, targetId: blockerInstanceId) ?? 0,
            ),
          );
          about(.block, state.findInPlay(blockerInstanceId)?.$2.cardId);
        case PlayCounterCardAction(:final handInstanceId):
          final card = inHand(handInstanceId);
          final amount = state.counterOf(card, catalog);
          about(.counter, card.cardId);
          if (amount > 0) {
            add(.counterCard);
            add(.counterAmount, amount / 1000);
            add(_step(.defenseHolds, (lead ?? 0) - amount));
          } else {
            add(.counterEvent);
            final power = _eventPower(state, card);
            add(.eventAmount, power / 1000);
            if ((lead ?? 0) - power < 0) {
              add(.eventStops);
            }
          }
        case PassCounterStepAction():
          add(.passCounter);
          add(_step(.defenseHolds, lead ?? 0));
        case ResolveLifeTriggerAction(:final activateTrigger):
          add(activateTrigger ? .useTrigger : .leaveTrigger);
          about(activateTrigger ? .use : .refuse, asking);
        case SelectTargetsAction(:final targetInstanceIds):
          if (targetInstanceIds.isEmpty) {
            add(.chooseNothing);
            about(.refuse, asking);
          }
          for (final id in targetInstanceIds) {
            if (id == ReturnEnergyEffect.active ||
                id == ReturnEnergyEffect.rested) {
              add(
                id == ReturnEnergyEffect.active ? .returnActive : .returnRested,
              );
              continue;
            }
            // Instances start with the seat that owned them from the start.
            final isOwn = id.startsWith(seat.name);
            add(isOwn ? .chooseOwn : .chooseTheirs);
            about(
              isOwn ? .chooseOwn : .chooseTheirs,
              _openCard(state, id)?.cardId,
            );
            if (state.findInPlay(id) case (final owner, final card)) {
              final power = state.effectivePower(owner, card, catalog) / 5000;
              if (owner == seat) {
                final fights =
                    id == state.battle?.attackerInstanceId ||
                    id == state.battle?.targetInstanceId ||
                    state.activePlayer == seat &&
                        state.canAttack(card, catalog);
                add(fights ? .chosenFights : .chosenIdle);
                add(.chosenPower, power);
              } else {
                add(.chosenTheirPower, power);
                if (card.rested) {
                  add(.chosenRested);
                }
              }
            }
          }
        case SelectRevealedCardAction(:final chosenInstanceId):
          add(chosenInstanceId == null ? .takeNothing : .take);
          about(.take, _openCard(state, chosenInstanceId)?.cardId);
        // Only people take several at once.
        case SelectRevealedCardsAction(:final chosenInstanceIds):
          add(chosenInstanceIds.isEmpty ? .takeNothing : .take);
          for (final id in chosenInstanceIds) {
            about(.take, _openCard(state, id)?.cardId);
          }
        case ConfirmAbilityAction(:final use, :final index):
          add(use ? .use : .refuse);
          about(use ? .use : .refuse, switch (state.pendingPrompt) {
            ConfirmAbilityPrompt(:final others)
                when index != null && index > 0 =>
              others[index - 1].sourceCardId,
            _ => asking,
          });
        case ChooseOptionAction(:final index):
          add(
            MoveFeature.values[MoveFeature.option1.index + math.min(3, index)],
          );
          about(index == 0 ? .use : .refuse, asking);
          if (index > 0) {
            about(
              CardRole.values[CardRole.option2.index + math.min(2, index - 1)],
              asking,
            );
          }
          if (index > 3) {
            add(.option5, (index - 3).toDouble());
          }
          if (state.pendingPrompt case ChooseOptionPrompt(
            howMany: true,
            :final labels,
            :final targetId,
          )) {
            final amount = labels.length - 1 - index;
            add(.howMany, amount / 3);
            if (targetId != null && amount > 0) {
              about(.gets, state.findInPlay(targetId)?.$2.cardId);
            }
          }
        case ArrangeCardsAction(:final top, :final bottom):
          // What comes sooner counts more.
          for (final (i, id) in top.indexed) {
            about(.top, _openCard(state, id)?.cardId, 1 / (1 + i));
          }
          for (final id in bottom) {
            about(.bottom, _openCard(state, id)?.cardId);
          }
        case EndMainPhaseAction():
          add(.endTurn);
          add(.endTurnWithEnergy, own.activeEnergy / 5);
          var ready = 0;
          for (final card in [own.leader, ...own.characters]) {
            ready += state.canAttack(card, catalog) ? 1 : 0;
          }
          add(.endTurnWithAttackers, ready / 3);
        case ConcedeAction():
      }
    }
    moveStarts.add(moveFeatures.length);
  }
}

/// Runs a [BotNetwork] forward for a [NetworkInput], and keeps the sums for the
/// trainer.
class NetworkRun {
  /// [isFixed] promises that nobody changes the numbers of [network] any more.
  /// It is faster then, and works out exactly the same.
  NetworkRun(this.network, {bool isFixed = false})
    : _pairs = isFixed && _NumberPairs.canHold(network.layout)
          ? _NumberPairs(network)
          : null;

  final BotNetwork network;
  final _NumberPairs? _pairs;
  late final Float64List firstSums = Float64List(network.layout.first);
  late final Float64List secondSums = Float64List(network.layout.second);

  /// Works out both layers for the state in [input].
  void readState(NetworkInput input) {
    if (_pairs case final pairs?) {
      pairs.readState(input, firstSums, secondSums);
      return;
    }
    final NetworkLayout(:first, :second) = network.layout;
    final values = network.values;
    final layout = network.layout;
    final sums = firstSums..fillRange(0, first, 0);
    final rows = input.rows;
    for (var r = 0; r < input.rowCount; r++) {
      final row = rows[r];
      for (var i = 0; i < first; i++) {
        sums[i] += values[row + i];
      }
    }
    var row = layout.denseAt;
    for (final amount in input.dense) {
      if (amount != 0) {
        for (var i = 0; i < first; i++) {
          sums[i] += amount * values[row + i];
        }
      }
      row += first;
    }
    final added = layout.hiddenAt + first * second;
    for (var j = 0; j < second; j++) {
      secondSums[j] = values[added + j];
    }
    row = layout.hiddenAt;
    for (var i = 0; i < first; i++) {
      final sum = sums[i];
      if (sum > 0) {
        for (var j = 0; j < second; j++) {
          secondSums[j] += sum * values[row + j];
        }
      }
      row += second;
    }
    for (var j = 0; j < second; j++) {
      if (secondSums[j] < 0) {
        secondSums[j] = 0;
      }
    }
  }

  /// How far the player is ahead. 0 is an even match, and `1 / (1 + exp(-x))`
  /// is the chance to win.
  double leadOf(NetworkInput input) {
    final values = network.values;
    final at = network.layout.valueAt;
    var sum = 0.0;
    for (var j = 0; j < network.layout.second; j++) {
      sum += secondSums[j] * values[at + j];
    }
    final dense = input.dense;
    for (var i = 0; i < dense.length; i++) {
      sum += dense[i] * values[at + network.layout.second + i];
    }
    return sum;
  }

  /// How good each move in [input] looks. A move that is 1 ahead of another is
  /// about three times as likely to be the best.
  Float64List scoresOf(NetworkInput input) {
    final layout = network.layout;
    final NetworkLayout(:second, :moveAt, :mixAt, :topAt) = layout;
    final values = network.values;
    final result = Float64List(input.moveCount);
    final mixed = _mixed;
    // The others would only add 0.
    final active = _active;
    var activeCount = 0;
    for (var j = 0; j < second; j++) {
      if (secondSums[j] != 0) {
        active[activeCount++] = j;
      }
    }
    final pairs = _pairs;
    // Most moves have features in common.
    _round++;
    final starts = input.moveStarts;
    final features = input.moveFeatures;
    final amounts = input.moveAmounts;
    for (var m = 0; m < result.length; m++) {
      var sum = 0.0;
      if (pairs == null) {
        mixed.setAll(0, secondSums);
      }
      for (var f = starts[m]; f < starts[m + 1]; f++) {
        final amount = amounts[f];
        final feature = features[f];
        if (_roundOf[feature] != _round) {
          _roundOf[feature] = _round;
          final row = moveAt + feature * (second + 1);
          var part = values[row + second];
          for (var a = 0; a < activeCount; a++) {
            final j = active[a];
            part += secondSums[j] * values[row + j];
          }
          _partOf[feature] = part;
        }
        if (pairs == null) {
          final mixRow = mixAt + feature * second;
          for (var j = 0; j < second; j++) {
            mixed[j] += amount * values[mixRow + j];
          }
        }
        sum += _partOf[feature] * amount;
      }
      pairs?.mix(input, m, secondSums, mixed);
      for (var j = 0; j < second; j++) {
        if (mixed[j] > 0) {
          sum += mixed[j] * values[topAt + j];
        }
      }
      result[m] = sum;
    }
    return result;
  }

  late final Float64List _mixed = Float64List(network.layout.second);
  late final Int32List _active = Int32List(network.layout.second);

  /// What each feature of a move adds by itself, and in which call of
  /// [scoresOf] that was worked out.
  late final Float64List _partOf = Float64List(network.layout.moves);
  late final Int32List _roundOf = Int32List(network.layout.moves);
  int _round = 0;
}

/// The numbers of both layers of a [BotNetwork], two in one, because a processor
/// can add and multiply two at a time.
///
/// Every sum is added up in the same order as one by one, so the results are
/// the same to the last bit. A browser has nothing like that.
class _NumberPairs {
  _NumberPairs(BotNetwork network)
    : _first = network.layout.first ~/ 2,
      _second = network.layout.second ~/ 2,
      _denseAt = network.layout.denseAt,
      _rows = _pairsOf(network.values, 0, network.layout.hiddenAt),
      _hidden = _pairsOf(
        network.values,
        network.layout.hiddenAt,
        network.layout.valueAt,
      ),
      _network = network;

  static const _isWeb = identical(0, 0.0);

  /// Both layers are worked out in steps of eight sums.
  static bool canHold(NetworkLayout layout) =>
      !_isWeb && layout.first % 8 == 0 && layout.second % 8 == 0;

  static Float64x2List _pairsOf(Float32List values, int from, int to) {
    final result = Float64x2List((to - from) ~/ 2);
    for (var i = 0; i < result.length; i++) {
      result[i] = Float64x2(values[from + 2 * i], values[from + 2 * i + 1]);
    }
    return result;
  }

  final int _first;
  final int _second;
  final int _denseAt;

  /// The rows of the cards and of the dense numbers.
  final Float64x2List _rows;

  /// What each first sum adds to the second ones, and then what is added to
  /// each of those anyway.
  final Float64x2List _hidden;

  final BotNetwork _network;

  /// What each feature of a move adds to each second sum. One that only judges
  /// tables never needs it.
  late final Float64x2List _mixes = _pairsOf(
    _network.values,
    _network.layout.mixAt,
    _network.layout.topAt,
  );

  /// Where the rows are that count now, and how much.
  final Int32List _places = Int32List(NetworkLayout.dense);
  final Float64x2List _amounts = Float64x2List(NetworkLayout.dense);
  late final Int32List _hiddenPlaces = Int32List(_first * 2);
  late final Float64x2List _hiddenAmounts = Float64x2List(_first * 2);

  void readState(NetworkInput input, Float64List first, Float64List second) {
    final numbers = _rows;
    final rows = input.rows;
    final rowCount = input.rowCount;
    final dense = input.dense;
    var count = 0;
    for (var i = 0; i < dense.length; i++) {
      if (dense[i] != 0) {
        _places[count] = _denseAt ~/ 2 + i * _first;
        _amounts[count++] = Float64x2.splat(dense[i]);
      }
    }
    for (var at = 0; at < _first; at += 4) {
      var a = Float64x2.zero();
      var b = Float64x2.zero();
      var c = Float64x2.zero();
      var d = Float64x2.zero();
      for (var r = 0; r < rowCount; r++) {
        final row = (rows[r] >> 1) + at;
        a += numbers[row];
        b += numbers[row + 1];
        c += numbers[row + 2];
        d += numbers[row + 3];
      }
      for (var i = 0; i < count; i++) {
        final row = _places[i] + at;
        final amount = _amounts[i];
        a += amount * numbers[row];
        b += amount * numbers[row + 1];
        c += amount * numbers[row + 2];
        d += amount * numbers[row + 3];
      }
      _write(first, 2 * at, a, b, c, d);
    }

    final hidden = _hidden;
    count = 0;
    for (var i = 0; i < first.length; i++) {
      if (first[i] > 0) {
        _hiddenPlaces[count] = i * _second;
        _hiddenAmounts[count++] = Float64x2.splat(first[i]);
      }
    }
    final added = first.length * _second;
    final none = Float64x2.zero();
    for (var at = 0; at < _second; at += 4) {
      var a = hidden[added + at];
      var b = hidden[added + at + 1];
      var c = hidden[added + at + 2];
      var d = hidden[added + at + 3];
      for (var i = 0; i < count; i++) {
        final row = _hiddenPlaces[i] + at;
        final amount = _hiddenAmounts[i];
        a += amount * hidden[row];
        b += amount * hidden[row + 1];
        c += amount * hidden[row + 2];
        d += amount * hidden[row + 3];
      }
      _write(
        second,
        2 * at,
        a.max(none),
        b.max(none),
        c.max(none),
        d.max(none),
      );
    }
  }

  /// Adds what the features of [move] say to the sums in [second], in [mixed].
  void mix(
    NetworkInput input,
    int move,
    Float64List second,
    Float64List mixed,
  ) {
    final mixes = _mixes;
    final features = input.moveFeatures;
    final amounts = input.moveAmounts;
    final from = input.moveStarts[move];
    final to = input.moveStarts[move + 1];
    for (var at = 0; at < _second; at += 4) {
      var a = Float64x2(second[2 * at], second[2 * at + 1]);
      var b = Float64x2(second[2 * at + 2], second[2 * at + 3]);
      var c = Float64x2(second[2 * at + 4], second[2 * at + 5]);
      var d = Float64x2(second[2 * at + 6], second[2 * at + 7]);
      for (var f = from; f < to; f++) {
        final row = features[f] * _second + at;
        final amount = Float64x2.splat(amounts[f]);
        a += amount * mixes[row];
        b += amount * mixes[row + 1];
        c += amount * mixes[row + 2];
        d += amount * mixes[row + 3];
      }
      _write(mixed, 2 * at, a, b, c, d);
    }
  }

  @pragma('vm:prefer-inline')
  static void _write(
    Float64List to,
    int at,
    Float64x2 a,
    Float64x2 b,
    Float64x2 c,
    Float64x2 d,
  ) {
    to[at] = a.x;
    to[at + 1] = a.y;
    to[at + 2] = b.x;
    to[at + 3] = b.y;
    to[at + 4] = c.x;
    to[at + 5] = c.y;
    to[at + 6] = d.x;
    to[at + 7] = d.y;
  }
}
