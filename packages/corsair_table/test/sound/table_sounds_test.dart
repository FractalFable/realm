import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/sound/table_sound.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

final class _Heard implements SoundOutput {
  final List<(TableSound, double)> all = [];

  /// Each stop, and whether it was only for what is still to come.
  final List<bool> stops = [];

  @override
  void prepare() {}

  @override
  void stop({bool onlyWaiting = false}) => stops.add(onlyWaiting);

  List<TableSound> get sounds => [for (final (sound, _) in all) sound];

  @override
  void play(
    TableSound sound, {
    required double volume,
    required Duration after,
    double pitch = 1,
  }) => all.add((sound, volume));
}

void main() {
  final catalog = buildStarterCatalog();
  final engine = GameEngine(catalog);

  GameState created({int seed = 7}) => engine
      .createMatch(
        matchId: 'sounds',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: seed,
      )
      .valueOrNull!;

  GameState step(GameState state, GameAction action, {PlayerSeat? by}) =>
      switch (engine.applyAction(
        state,
        by ?? state.pendingPrompt?.player ?? state.activePlayer,
        action,
      )) {
        EngineOk(:final value) => value,
        EngineErr(:final error) => fail(error.message),
      };

  TableActive table(
    GameState state, {
    ViewerRole view = .p1,
    TableMode mode = .soloBot,
    String? errorBanner,
  }) => TableActive(
    mode: mode,
    projectedState: projectGameState(state, view),
    p1Handle: 'Alpha',
    p2Handle: 'Beta',
    errorBanner: errorBanner,
  );

  List<TableSound> heard(
    GameState before,
    GameState after, {
    ViewerRole view = .p1,
  }) => [
    for (final (:sound, after: _) in tableSoundsBetween(
      table(before, view: view),
      table(after, view: view),
    ))
      sound,
  ];

  /// Plays whole matches between two bots, and returns every step of them.
  Iterable<(GameState, GameState, GameAction)> played(
    int seed, {
    CardCatalog? cards,
  }) sync* {
    final rules = GameEngine(cards ?? catalog);
    final bot = SoloBot(cards ?? catalog);
    var state = created(seed: seed);
    for (var i = 0; i < 2000 && !state.isGameOver; i++) {
      final seat =
          state.pendingPrompt?.player ??
          (state.battle?.defenderSeat ?? state.activePlayer);
      final action = bot.chooseAction(state, seat);
      final next = rules.applyAction(state, seat, action).valueOrNull!;
      yield (state, next, action);
      state = next;
    }
    expect(state.isGameOver, isTrue);
  }

  test('every sound has a small file, and every file is a sound', () {
    final files = {
      for (final file in Directory('sounds').listSync().whereType<File>())
        if (file.path.endsWith('.mp3')) file.uri.pathSegments.last: file,
    };
    expect(files.keys, {
      for (final sound in TableSound.values) '${sound.name}.mp3',
    });
    final list = File('sounds/README.md').readAsStringSync();
    for (final MapEntry(key: name, value: file) in files.entries) {
      expect(file.lengthSync(), inInclusiveRange(200, 60000), reason: name);
      expect(list, contains('| `$name` |'));
    }
  });

  test('a match is shuffled when it starts, but not when it goes on', () {
    final start = created();
    expect(tableSoundsAtStart(table(start)).single.sound, TableSound.shuffle);
    expect(tableSoundsAtStart(table(start, mode: .replay)), isEmpty);
    // The bot can have chosen before the table is seen.
    final chosen = step(start, const ChooseTurnOrderAction(goFirst: true));
    expect(tableSoundsAtStart(table(chosen)).single.sound, TableSound.shuffle);
    var later = chosen;
    for (var i = 0; i < 2; i++) {
      later = step(later, const MulliganAction(keepHand: true));
    }
    expect(tableSoundsAtStart(table(later)), isEmpty);
  });

  test('a new opening hand is a shuffle, for both players', () {
    final asked = step(created(), const ChooseTurnOrderAction(goFirst: true));
    final changed = step(asked, const MulliganAction(keepHand: false));
    final kept = step(asked, const MulliganAction(keepHand: true));
    for (final view in [ViewerRole.p1, ViewerRole.p2]) {
      expect(heard(asked, changed, view: view), [TableSound.shuffle]);
      expect(
        heard(asked, kept, view: view),
        isNot(contains(TableSound.shuffle)),
      );
    }
  });

  test('whole matches sound like what happens in them', () {
    final all = <TableSound>{};
    for (var seed = 1; seed <= 6; seed++) {
      for (final (before, after, action) in played(seed)) {
        for (final view in [
          ViewerRole.p1,
          ViewerRole.p2,
          ViewerRole.spectator,
        ]) {
          final sounds = heard(before, after, view: view);
          final reason = '$action seen by $view in match $seed: $sounds';
          all.addAll(sounds);
          expect(sounds.length, lessThan(14), reason: reason);
          switch (action) {
            case DeclareAttackAction():
              expect(sounds, contains(TableSound.attack), reason: reason);
            case PlayCounterCardAction():
              expect(sounds, contains(TableSound.counter), reason: reason);
            case PlayCardAction():
              expect(sounds, contains(TableSound.play), reason: reason);
            case AttachEnergyAction():
              expect(sounds, contains(TableSound.energy), reason: reason);
            case DeclareBlockerAction(blockerInstanceId: _?):
              expect(sounds, contains(TableSound.block), reason: reason);
            default:
          }
          if (after.isGameOver) {
            expect(
              sounds,
              contains(
                view.seat == after.winner?.opponent
                    ? TableSound.lose
                    : TableSound.win,
              ),
              reason: reason,
            );
          }
          if (after.activePlayer != before.activePlayer && !after.isGameOver) {
            expect(
              sounds.contains(TableSound.yourTurn),
              view.seat == after.activePlayer,
              reason: reason,
            );
          }
        }
      }
    }
    expect(
      all,
      containsAll(<TableSound>[.hit, .fendedOff, .damage, .knockOut, .ability]),
    );
  });

  test('a hit is heard before the Life that it costs', () {
    for (final (before, after, _) in played(1)) {
      final sounds = {
        for (final (:sound, :after) in tableSoundsBetween(
          table(before),
          table(after),
        ))
          sound: after,
      };
      if (sounds[TableSound.damage] case final damage?
          when sounds.containsKey(TableSound.hit)) {
        expect(damage, greaterThan(sounds[TableSound.hit]!));
        return;
      }
    }
    fail('Nobody lost Life.');
  });

  test('a search of the whole deck is a shuffle, one of its top is not', () {
    // The same cards, but they look through everything.
    final whole = CardCatalog.fromManifest(
      CardPackManifest.fromJson(
        jsonDecode(
          jsonEncode(catalog.manifest.toJson()).replaceAll(
            RegExp('"kind":"searchTopDeck","lookCount":5'),
            '"kind":"searchDeck"',
          ),
        ) as Map<String, Object?>,
      ),
    );
    for (final (cards, isShuffled) in [(catalog, false), (whole, true)]) {
      var searches = 0;
      for (var seed = 1; seed <= 4; seed++) {
        for (final (before, after, _) in played(seed, cards: cards)) {
          final isSearch = after.log
              .skip(before.log.length)
              .any((entry) => entry.type == 'searchResolved');
          if (!isSearch) continue;
          searches++;
          for (final view in ViewerRole.values) {
            expect(
              heard(before, after, view: view).contains(TableSound.shuffle),
              isShuffled,
              reason: after.log.last.message,
            );
          }
        }
      }
      expect(searches, greaterThan(0));
    }
  });

  test('what was missed without a connection is not heard', () {
    final (before, after, _) = played(
      1,
    ).firstWhere((step) => heard(step.$1, step.$2).contains(TableSound.damage));
    final back = table(after, mode: .online);
    final gone = table(before, mode: .online);
    expect(tableSoundsBetween(gone, back), isNotEmpty);
    expect(
      tableSoundsBetween(gone.copyWith(reconnecting: true), back),
      isEmpty,
    );
  });

  test('a replay is heard step by step, but not when it jumps', () {
    final (before, after, _) = played(
      1,
    ).firstWhere((step) => heard(step.$1, step.$2).contains(TableSound.damage));
    final from = table(before, mode: .replay).copyWith(replayStep: 4);
    final to = table(after, mode: .replay);
    expect(tableSoundsBetween(from, to.copyWith(replayStep: 5)), isNotEmpty);
    expect(tableSoundsBetween(from, to.copyWith(replayStep: 9)), isEmpty);
    expect(tableSoundsBetween(from, to.copyWith(replayStep: 3)), isEmpty);
  });

  test('a reaction of the other player is heard, an own one is not', () {
    final state = table(created());
    TableActive after(PlayerSeat seat) =>
        state.copyWith(emotes: {seat: (emote: .hello, sentAtMs: 1)});
    expect(
      tableSoundsBetween(state, after(.p2)).single.sound,
      TableSound.reaction,
    );
    expect(tableSoundsBetween(after(.p2), after(.p2)), isEmpty);
    expect(tableSoundsBetween(state, after(.p1)), isEmpty);
  });

  test('a refused move is heard once', () {
    final state = created();
    final fine = table(state);
    final refused = table(state, errorBanner: 'No.');
    expect(tableSoundsBetween(fine, refused).single.sound, TableSound.refused);
    expect(tableSoundsBetween(refused, refused), isEmpty);
    expect(tableSoundsBetween(refused, fine), isEmpty);
  });

  group('GameSounds', () {
    test('keeps what the player chose', () {
      final storage = MemoryAppStorage();
      GameSounds(storage)
        ..volume = 3
        ..isOn = false;
      final again = GameSounds(storage);
      expect((again.volume, again.isOn), (3, false));
      again.isOn = true;
      expect(GameSounds(storage).isOn, isTrue);
    });

    test('is on at first, and reads a damaged volume', () {
      final sounds = GameSounds(
        MemoryAppStorage()..write('sound.volume', '400'),
      );
      expect((sounds.volume, sounds.isOn), (GameSounds.maxVolume, true));
      final other = GameSounds(MemoryAppStorage()..write('sound.volume', 'x'));
      expect(other.volume, 6);
    });

    test('is silent when it is off or at zero', () {
      final output = _Heard();
      final sounds = GameSounds(MemoryAppStorage(), output: output)
        ..isOn = false
        ..play(.hit)
        ..isOn = true
        ..volume = 0
        ..play(.hit);
      expect(output.all, isEmpty);
      // Also what was already playing.
      expect(output.stops, [false]);
      sounds
        ..volume = 10
        ..play(.damage)
        ..volume = 5
        ..play(.damage);
      expect(output.all, [(TableSound.damage, 1.0), (TableSound.damage, 0.25)]);
    });
  });

  group('a card is heard as it leaves the deck', () {
    late _Heard output;
    late TableActive shown;
    late TableCubit cubit;

    /// The table gets a new state just after the first of the two frames.
    Future<void> show(WidgetTester tester, TableActive next) async {
      cubit.emit(shown = next);
      await tester.pump();
      await tester.pump();
    }

    Future<void> open(
      WidgetTester tester,
      TableActive first, {
      bool disableAnimations = false,
    }) async {
      output = _Heard();
      final sounds = GameSounds(MemoryAppStorage(), output: output);
      addTearDown(sounds.dispose);
      cubit = TableCubit(catalog: catalog);
      addTearDown(cubit.close);
      cubit.emit(shown = first);
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        SoundScope(
          sounds: sounds,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: 0xFF6B2D5C,
            ),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: disableAnimations),
                child: BlocProvider.value(
                  value: cubit,
                  child: const GameTableScreen(),
                ),
              ),
            ),
          ),
        ),
      );
    }

    int drawn() => output.sounds.where((sound) => sound == .draw).length;

    /// How many cards of the hand have arrived.
    int inHand(WidgetTester tester) => [
      for (final card in shown.projectedState.boardOf(.p1).visibleHand!)
        ...tester
            .widgetList<Opacity>(
              find.descendant(
                of: _key('hand_place_${card.instanceId}'),
                matching: find.byType(Opacity),
              ),
            )
            .take(1),
    ].where((place) => place.opacity == 1).length;

    /// Lets the cards come, and checks that none is there before it is heard.
    Future<void> watch(WidgetTester tester, int before) async {
      for (var i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final arrived = inHand(tester) - before;
        expect(drawn(), greaterThanOrEqualTo(arrived), reason: 'frame $i');
      }
    }

    // The player is asked first, and so also about a new hand.
    final start = created(seed: 2);
    final dealt = step(start, const ChooseTurnOrderAction(goFirst: true));
    assert(dealt.pendingPrompt?.player == .p1, 'It is the other player.');

    testWidgets('when the player chose who begins', (tester) async {
      await open(tester, table(start));
      await tester.pumpAndSettle();
      expect(output.sounds, [TableSound.shuffle]);
      await show(tester, table(dealt));
      expect((drawn(), inHand(tester)), (0, 0));
      await watch(tester, 0);
      expect((drawn(), inHand(tester)), (5, 5));
    });

    testWidgets('when the table opens with the hands dealt', (tester) async {
      await open(tester, table(dealt));
      expect(output.sounds, [TableSound.shuffle]);
      expect(inHand(tester), 0);
      // The deck is shuffled first.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 600));
      expect((drawn(), inHand(tester)), (0, 0));
      await watch(tester, 0);
      expect((drawn(), inHand(tester)), (5, 5));
    });

    testWidgets('when another match starts at the same table', (tester) async {
      await open(tester, table(start));
      await tester.pumpAndSettle();
      final next = engine
          .createMatch(
            matchId: 'again',
            p1Deck: buildStarterDeck(.red),
            p2Deck: buildStarterDeck(.blue),
            seed: 8,
          )
          .valueOrNull!;
      output.all.clear();
      await show(
        tester,
        table(step(next, const ChooseTurnOrderAction(goFirst: false))),
      );
      expect(output.sounds, [TableSound.shuffle]);
      expect(inHand(tester), 0);
      await watch(tester, 0);
      expect((drawn(), inHand(tester)), (5, 5));
    });

    testWidgets('when the player takes a new hand', (tester) async {
      await open(tester, table(dealt));
      await tester.pumpAndSettle();
      output.all.clear();
      await show(
        tester,
        table(step(dealt, const MulliganAction(keepHand: false))),
      );
      expect(output.sounds, [TableSound.shuffle]);
      expect(inHand(tester), 0);
      await watch(tester, 0);
      expect((drawn(), inHand(tester)), (5, 5));
    });

    testWidgets('when the other player takes a new hand', (tester) async {
      final asked = step(dealt, const MulliganAction(keepHand: true));
      await open(tester, table(asked));
      await tester.pumpAndSettle();
      output.all.clear();
      await show(
        tester,
        table(step(asked, const MulliganAction(keepHand: false))),
      );
      expect((drawn(), inHand(tester)), (0, 5));
      await tester.pumpAndSettle();
      expect(output.sounds.first, TableSound.shuffle);
      expect(drawn(), 5);
    });

    testWidgets('each of many that are drawn at once', (tester) async {
      await open(tester, table(dealt));
      await tester.pumpAndSettle();
      output.all.clear();
      final board = dealt.p1;
      await show(
        tester,
        table(
          dealt.copyWith(
            sequence: dealt.sequence + 1,
            p1: board.copyWith(
              hand: [...board.hand, ...board.deck.take(7)],
              deck: board.deck.skip(7).toList(),
            ),
          ),
        ),
      );
      await watch(tester, 5);
      expect((drawn(), inHand(tester)), (7, 12));
    });

    testWidgets('when a turn begins', (tester) async {
      final (before, after, _) = played(3).firstWhere(
        (step) =>
            step.$1.activePlayer == .p2 &&
            step.$2.activePlayer == .p1 &&
            step.$2.p1.hand.length == step.$1.p1.hand.length + 1,
      );
      await open(tester, table(before));
      await tester.pumpAndSettle();
      output.all.clear();
      final had = inHand(tester);
      await show(tester, table(after));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      // First the words of the turn.
      expect((drawn(), inHand(tester)), (0, had));
      for (var i = 0; i < 100 && drawn() == 0; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect((drawn(), inHand(tester)), (1, had));
      await tester.pumpAndSettle();
      expect((drawn(), inHand(tester)), (1, had + 1));
    });

    testWidgets('and once, where animations are off', (tester) async {
      await open(tester, table(start), disableAnimations: true);
      await tester.pumpAndSettle();
      await show(tester, table(dealt));
      await tester.pumpAndSettle();
      expect(output.sounds, [TableSound.shuffle, TableSound.draw]);
      expect(inHand(tester), 5);
    });

    testWidgets('but not when it was missed', (tester) async {
      await open(
        tester,
        table(start, mode: .online).copyWith(reconnecting: true),
      );
      await tester.pump(const Duration(seconds: 3));
      output.all.clear();
      await show(tester, table(dealt, mode: .online));
      await tester.pump(const Duration(seconds: 3));
      expect(output.all, isEmpty);
    });
  });

  for (final brightness in Brightness.values) {
    for (final color in [0xFF6B2D5C, 0xFF1F7A4D]) {
      testWidgets('the player turns sounds down and off at the table, '
          '${brightness.name} $color', (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final output = _Heard();
        final sounds = GameSounds(MemoryAppStorage(), output: output);
        addTearDown(sounds.dispose);
        final repo = FakeMatchSessionRepository();
        addTearDown(repo.dispose);
        final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
        addTearDown(cubit.close);
        await cubit.joinOnlineMatch(matchId: 'sounds');
        repo.emit(
          MatchSnapshotMessage(
            state: projectGameState(created(), .p1),
            p1Handle: 'Alpha',
            p2Handle: 'Beta',
          ),
        );
        await tester.pumpWidget(
          SoundScope(
            sounds: sounds,
            child: RealmApp(
              title: 'Example Realm',
              branding: AppBranding(
                name: 'Example Venue',
                primaryColorArgb: color,
              ),
              brightness: brightness,
              home: BlocProvider.value(
                value: cubit,
                child: GameTableScreen(
                  onOpenSettings: (context) => unawaited(
                    showRealmDialog<void>(
                      context: context,
                      builder: (context) => RealmDialog(
                        title: const Text('Sound'),
                        fillsWidth: true,
                        content: SoundOptions(sounds: sounds),
                        actions: [
                          RealmButton(
                            key: const ValueKey('close'),
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Done'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(output.sounds, [TableSound.shuffle]);

        output.all.clear();
        await tester.tap(_key('corsair_table_menu'));
        await tester.pumpAndSettle();
        await tester.tap(_key('corsair_table_settings'));
        await tester.pumpAndSettle();
        expect(output.sounds, [TableSound.tap, TableSound.tap]);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        // The new volume can be heard, once.
        output.all.clear();
        await tester.drag(_key('corsair_sound_volume'), const Offset(-400, 0));
        await tester.pump(const Duration(seconds: 1));
        expect(sounds.volume, 0);
        await tester.tapAt(tester.getCenter(_key('corsair_sound_volume')));
        await tester.pump(const Duration(seconds: 1));
        expect(sounds.volume, 5);
        expect(output.sounds, [TableSound.play]);

        await tester.tap(_key('corsair_sound_switch'));
        await tester.pumpAndSettle();
        output.all.clear();
        await tester.tap(_key('close'));
        await tester.pumpAndSettle();
        expect(sounds.isOn, isFalse);
        expect(output.all, isEmpty);

        // The match is heard, and nothing of it after leaving the table.
        sounds.isOn = true;
        final chosen = step(
          created(),
          const ChooseTurnOrderAction(goFirst: true),
        );
        for (final state in [
          chosen,
          step(chosen, const MulliganAction(keepHand: false)),
        ]) {
          output.all.clear();
          repo.emit(
            MatchSnapshotMessage(
              state: projectGameState(state, .p1),
              p1Handle: 'Alpha',
              p2Handle: 'Beta',
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(output.sounds, [
          TableSound.shuffle,
          ...List.filled(5, TableSound.draw),
        ]);
        output.stops.clear();
        await tester.pumpWidget(const SizedBox());
        expect(output.stops, [true]);
        semantics.dispose();
      });
    }
  }
}
