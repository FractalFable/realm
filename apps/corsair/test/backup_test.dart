import 'dart:convert';

import 'package:corsair/src/backup_parts.dart';
import 'package:corsair/src/corsair_app.dart';
import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_backup/corsair_backup.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Without an account or a server, as on the player's own computer.
class _Device {
  final storage = MemoryAppStorage();
  final catalog = buildDefaultCorsairCatalog();

  late final decks = LocalDeckRepository(catalog: catalog, storage: storage);
  late final lists = SyncedCardListRepository(
    remote: FakeCardLists(),
    storage: storage,
    accountId: () => null,
  );
  late final looks = PlayerLooks(storage, files: FakePictureFiles());
  final cardFiles = MemoryCardPictureStore();
  late final cardPictures = CardPictures(cardFiles, files: FakePictureFiles());
  late final parts = corsairBackupParts(
    storage: storage,
    catalog: catalog,
    decks: decks,
    cardLists: lists,
    looks: looks,
    cardPictures: cardPictures,
  );
  late final looksPart = parts.whereType<LooksBackup>().single;
  late final voyages = VoyageStore(storage);
  late final voyageFights = LocalMatchStore(storage, slot: 'voyage');
  late final arena = ArenaStore(storage);
  late final tournaments = BotTournamentStore(storage);
  late final logs = MatchLogStore(storage);

  /// What a file would have.
  Future<Map<String, Object>> backUp() async {
    final json = {
      for (final part in parts) part.name: ?(await part.backUp()).valueOrNull,
    };
    return BackupFile.decode(
      BackupFile(savedAt: DateTime(2026), parts: json).encode(),
    ).valueOrNull!.parts;
  }

  Future<List<String>> restore(Map<String, Object> json) async => [
    for (final part in parts)
      if (json[part.name] case final json?) ...await part.restore(json),
  ];

  List<String?> describe(Map<String, Object> json) => [
    for (final part in parts)
      if (json[part.name] case final json?) part.describe(json),
  ];

  VoyageRun sail(int seed) {
    final engine = VoyageEngine(catalog);
    final leader = engine.startLeaders(seed).first;
    final run = engine.sail(engine.start(seed: seed, leaderId: leader.id), 0);
    voyages.save(run);
    return run;
  }

  /// Drafts a whole deck for the arena.
  ArenaRun draft(int seed) {
    final engine = ArenaEngine(catalog);
    var run = ArenaRun(seed: seed);
    run = engine.chooseLeader(run, engine.leaderOffers(run).first.id);
    while (engine.stageOf(run) == .draft) {
      run = engine.pick(run, engine.offerIn(run)!.cards.first.id);
    }
    arena.save(run);
    return run;
  }

  /// Begins a tournament against bots.
  BotTournament compete(int seed) {
    final run = BotTournamentRules.start(
      catalog,
      deck: buildStarterDeck(.red),
      playerName: 'You',
      players: 4,
      difficulty: .novice,
      seed: seed,
    );
    tournaments.save(run);
    return run;
  }

  /// Leaves a match after an action, or gives it up.
  Future<void> play(String id, {String? slot, bool givesUp = false}) async {
    final table = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage, slot: slot),
      matchLogs: logs,
    );
    await table.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      botDeck: buildStarterDeck(.blue),
      seed: 7,
      matchId: id,
    );
    final state = replayToStep(
      catalog,
      table.localReplayRecord!,
      table.localReplayRecord!.actions.length,
    ).valueOrNull!;
    await table.submitAction(SoloBot(catalog).chooseAction(state, .p1));
    if (givesUp) {
      await table.concede();
    }
    await table.close();
  }

  /// Goes on with the match that was left, and gives it up.
  Future<void> giveUpKept() async {
    final table = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage),
      matchLogs: logs,
    );
    expect(await table.resumeLocalMatch(.soloBot), isTrue);
    await table.concede();
    await table.close();
    expect(LocalMatchStore(storage).load(.soloBot), isNull);
  }

  Future<void> saveDeck(String name, {int less = 1, String? id}) async {
    final deck = buildStarterDeck(.red);
    final [first, ...rest] = deck.mainDeck;
    final result = await decks.saveDeck(
      SaveDeckRequest(
        id: id,
        name: name,
        leaderId: deck.leaderId,
        mainDeck: [
          DeckEntry(cardId: first.cardId, count: first.count - less),
          ...rest,
        ],
      ),
    );
    expect(result.isOk, isTrue);
  }

  /// Something of everything.
  Future<void> fill() async {
    sail(5);
    voyages.saveProgress(
      VoyageProgress(
        won: 2,
        leaders: const {'CUSTOM'},
        survived: const {1: 12, 2: 9},
      ),
    );
    await play('fight', slot: 'voyage');
    draft(5);
    arena.saveBest(3);
    await play('bout', slot: 'arena');
    compete(5);
    await play('game', slot: 'botTournament');
    await play('lesson', slot: 'learning');
    LearningStore(storage).save(
      LearningProgress(
        pathId: 'red',
        paths: {'red': PathProgress(stepsWon: 3, matches: 4)},
      ),
    );
    await play('done', givesUp: true);
    ReplayFlagStore(storage).save(
      logs.loadAll().last.replay,
      ReplayFlags(const [ReplayFlag(step: 1, note: 'Here')]),
    );
    await play('open');
    await saveDeck('Mine');
    final bots = soloDecks(
      catalog: catalog,
      saved: (await decks.listDecks()).valueOrNull!,
    );
    BotDeckStore(storage).turn([bots.first, bots.last], isOn: false);
    await lists.change(const [
      CardStep('EX01-002', owned: 3),
      CardStep('EX01-003', wanted: 1),
    ]);
    await cardPictures.add('EX01-001', utf8.encode('a dog'));
    await looks.add(
      utf8.encode('a sea'),
      .mat,
      id: 'sea',
      crop: const PictureCrop(x: 0.25, zoom: 2),
    );
    looks.look = const PlayerLook(
      mine: SideLook(mat: OwnPicture('sea'), sleeve: DrawnDesign(.rays, .rose)),
      leaders: {
        'EX01-001': LeaderLook(
          side: SideLook(mat: OwnPicture('sea')),
          arrow: .fire,
        ),
      },
    );
  }
}

void main() {
  test('a new device gets everything', () async {
    final old = _Device();
    await old.fill();
    final json = await old.backUp();
    expect(json.keys, [for (final part in old.parts) part.name]);
    expect(old.describe(json), [
      startsWith(
        'Voyage: won on level 2, 1 special Leader beaten, survival record of '
        '12 wins, one under',
      ),
      'Arena: best run with 3 wins, one under way with 0 wins and 0 losses',
      'Bot Tournament: one of 4 players, in round 1',
      'Learning Path: 3 steps done',
      '6 past matches, 1 result for your win rates',
      'Flags in 1 replay',
      '1 unfinished match',
      '1 deck',
      'Bot Decks: 2 turned off',
      '2 cards on your lists',
      'Look of the table, with 1 own picture',
      '1 picture of cards',
    ]);

    final fresh = _Device();
    expect(await fresh.backUp(), isEmpty);
    expect(await fresh.restore(json), [
      'What you reached on your voyages is back.',
      'The voyage that was under way is back.',
      'Your best result in the arena is back.',
      'The arena run that was under way is back.',
      'The tournament against bots is back.',
      'Your progress on the Learning Path is back.',
      'Your unfinished match there is back.',
      '6 past matches are back.',
      '1 result for your win rates is back.',
      'Flags in 1 replay are back.',
      '1 unfinished match is back.',
      '1 deck is back.',
      'Bot Decks: 2 turned off again.',
      '2 cards are back on your lists.',
      'Your playmats, sleeves, and colors are back.',
      '1 own picture is back.',
      '1 picture of cards is back.',
    ]);
    // The deck has another ID, and the time at which it came back.
    final again = await fresh.backUp();
    Object without(Map<String, Object> json) => {...json}..remove('decks');
    expect(jsonEncode(without(again)), jsonEncode(without(json)));
    expect(fresh.looks.cropOf('sea'), const PictureCrop(x: 0.25, zoom: 2));
    expect(fresh.decks.ownDecks.single.name, 'Mine');
    expect(
      fresh.storage.texts.keys.toSet(),
      old.storage.texts.keys.toSet(),
      reason: 'Something is kept that no part knows.',
    );
  });

  test('a deck that changed after it was turned off comes back off', () async {
    final old = _Device();
    await old.saveDeck('Mine');
    Future<List<SoloDeck>> own(_Device device) async => soloDecks(
      catalog: old.catalog,
      saved: (await device.decks.listDecks()).valueOrNull!,
      onlyLegal: false,
    ).where((deck) => deck.isOwn).toList();
    final [mine] = await own(old);
    BotDeckStore(old.storage).turn([mine], isOn: false);
    await old.saveDeck('Changed', id: mine.id);

    final fresh = _Device();
    await fresh.restore(await old.backUp());
    final [back] = await own(fresh);
    expect(back.deck.name, 'Changed');
    expect(BotDeckStore(fresh.storage).offAmong([back]), {back.id});
  });

  test('restoring twice changes nothing', () async {
    final device = _Device();
    await device.fill();
    final json = await device.backUp();
    final before = {...device.storage.texts};
    expect(await device.restore(json), [
      'Voyage: all of it was here.',
      'Arena: all of it was here.',
      'Bot Tournament: all of it was here.',
      'Learning Path: all of it was here.',
      '6 past matches were still here.',
      'Flags in replays: all of them were here.',
      '1 deck was still here.',
      'Bot Decks: all of it was here.',
      'Card lists: all of it was here.',
      'Look of the table: all of it was here.',
      'Pictures of cards: what is here stays.',
    ]);
    expect(device.storage.texts, before);
  });

  test('what is newer here stays', () async {
    final old = _Device();
    await old.fill();
    final json = await old.backUp();

    final now = _Device();
    final run = now.sail(6);
    now.voyages.saveProgress(VoyageProgress(won: 1, leaders: const {'OTHER'}));
    await now.play('other fight', slot: 'voyage');
    final draft = now.draft(6);
    now.arena.saveBest(5);
    await now.play('other bout', slot: 'arena');
    await now.play('other');
    // The same deck, changed in another way.
    await now.saveDeck('Mine', less: 2);
    await now.lists.change(const [CardStep('EX01-003', owned: 1)]);
    now.looks.look = const PlayerLook(appColor: .teal);

    expect(await now.restore(json), [
      'What you reached on your voyages is back.',
      startsWith('The voyage in the backup was left out'),
      startsWith('The arena run in the backup was left out'),
      'The tournament against bots is back.',
      'Your progress on the Learning Path is back.',
      'Your unfinished match there is back.',
      '6 past matches are back.',
      '1 result for your win rates is back.',
      'Flags in 1 replay are back.',
      '1 unfinished match left out, for another one here.',
      '1 deck is back.',
      'Bot Decks: 2 turned off again.',
      '1 card is back on your lists.',
      'Look of the table: what you have chosen here stays.',
      '1 own picture is back.',
      '1 picture of cards is back.',
    ]);
    expect(now.looks.look, const PlayerLook(appColor: .teal));
    expect(jsonEncode(now.voyages.load()), jsonEncode(run));
    expect(now.voyages.loadProgress().won, 2);
    expect(now.voyages.loadProgress().survived, {1: 12, 2: 9});
    expect(now.voyages.loadProgress().leaders, {'OTHER', 'CUSTOM'});
    String? open(String? slot) =>
        LocalMatchStore(now.storage, slot: slot).load(.soloBot)?.record.matchId;
    expect((open('voyage'), open(null)), ('other fight', 'other'));
    expect(open('arena'), 'other bout');
    expect(jsonEncode(now.arena.load()), jsonEncode(draft));
    expect(now.arena.loadBest(), 5);
    expect(now.logs.ids, hasLength(9));
    expect(now.decks.ownDecks, hasLength(2));
    final lists = (await now.lists.load()).valueOrNull!.lists;
    expect(lists['EX01-003'], const CardCounts(owned: 1));
    expect(lists['EX01-002'], const CardCounts(owned: 3));
  });

  test('a voyage that has ended since stays over', () async {
    final device = _Device();
    final run = device.sail(5);
    final json = await device.backUp();
    device.voyages.save(run.copyWith(stop: const VoyageOver(hasWon: false)));
    final before = {...device.storage.texts};
    expect(await device.restore(json), ['Voyage: all of it was here.']);
    expect(device.storage.texts, before);
  });

  test('a tournament goes on with its game, unless another one does', () async {
    final old = _Device();
    final run = old.compete(5);
    await old.play('game', slot: 'botTournament');
    final json = await old.backUp();
    final over = BotTournamentRules.leave(run);

    final busy = _Device()..compete(6);
    expect(await busy.restore({'botTournament': json['botTournament']!}), [
      startsWith('The tournament against bots in the backup was left out'),
    ]);
    expect(busy.tournaments.load()!.seed, 6);

    // What has happened in it since stays.
    final later = _Device()..tournaments.save(over);
    await later.restore(json);
    expect(later.tournaments.load()!.isPlaying, isFalse);

    final fresh = _Device();
    await fresh.restore(json);
    expect(fresh.tournaments.load()!.seed, 5);
    expect(
      LocalMatchStore(
        fresh.storage,
        slot: 'botTournament',
      ).load(.soloBot)!.record.matchId,
      'game',
    );

    // As after signing out.
    final matches = LocalMatchStore(fresh.storage, slot: 'botTournament')
      ..forgetAll();
    final again = {'botTournament': json['botTournament']!};
    expect(await fresh.restore(again), [
      'The unfinished game of your tournament against bots is back.',
    ]);
    expect(matches.load(.soloBot)!.record.matchId, 'game');
    expect(await fresh.restore(again), ['Bot Tournament: all of it was here.']);

    final damaged = _Device();
    expect(
      await damaged.restore({
        'botTournament': {'run': 3},
      }),
      ['Bot Tournament: it is damaged in the backup.'],
    );
    expect(damaged.tournaments.load(), isNull);
  });

  test('an arena run that has ended since stays over', () async {
    final device = _Device();
    final run = device.draft(5);
    final json = await device.backUp();
    device.arena.save(run.copyWith(losses: 3));
    final before = {...device.storage.texts};
    expect(await device.restore(json), ['Arena: all of it was here.']);
    expect(device.storage.texts, before);
  });

  test('a damaged arena run does not take the best result along', () async {
    final old = _Device()
      ..draft(5)
      ..arena.saveBest(4);
    final json = await old.backUp();
    (json['arena']! as Map<String, Object?>)['run'] = 3;
    final fresh = _Device();
    expect(await fresh.restore(json), [
      'Your best result in the arena is back.',
      'Arena: a part of it is damaged in the backup.',
    ]);
    expect(fresh.arena.loadBest(), 4);
    expect(fresh.arena.load(), isNull);
  });

  test('a voyage that is over makes room, with its fight', () async {
    final old = _Device();
    await old.fill();
    final json = await old.backUp();
    final now = _Device();
    now.voyages.save(
      now.sail(6).copyWith(stop: const VoyageOver(hasWon: true)),
    );
    await now.play('stale', slot: 'voyage');
    expect(
      await now.restore(json),
      contains(startsWith('The voyage that was')),
    );
    expect(now.voyages.load()!.seed, 5);
    expect(now.voyageFights.load(.soloBot)!.record.matchId, 'fight');
  });

  test('two decks with the same cards are two decks', () async {
    final old = _Device();
    await old.saveDeck('Mine');
    await old.saveDeck('Copy of mine');
    // Also one that is a starter deck with another name.
    await old.saveDeck('My starter', less: 0);
    final fresh = _Device();
    expect(await fresh.restore(await old.backUp()), ['3 decks are back.']);
    expect(
      [for (final deck in fresh.decks.ownDecks) deck.name],
      ['Mine', 'Copy of mine', 'My starter'],
    );
  });

  test('a match that has ended since does not come back', () async {
    final device = _Device();
    await device.play('same');
    final json = await device.backUp();
    await device.giveUpKept();
    final before = {...device.storage.texts};
    expect(await device.restore(json), ['1 past match was still here.']);
    expect(device.storage.texts, before);

    // So many matches later that its log is gone.
    device.storage.texts.removeWhere((name, _) => name.startsWith('match_log'));
    expect(await device.restore(json), ['1 past match is back.']);
    expect(LocalMatchStore(device.storage).load(.soloBot), isNull);
  });

  test('a match that was started once more comes back', () async {
    final old = _Device();
    for (final slot in [null, 'learning']) {
      await old.play('same', slot: slot, givesUp: true);
      await old.play('same', slot: slot);
    }
    LearningStore(old.storage).save(
      LearningProgress(pathId: 'red', paths: {'red': PathProgress(matches: 1)}),
    );
    final fresh = _Device();
    final news = await fresh.restore(await old.backUp());
    expect(news, contains('1 unfinished match is back.'));
    expect(news, contains('Your unfinished match there is back.'));
  });

  test('a fight and a lesson come back also if only they are gone', () async {
    final device = _Device();
    await device.fill();
    final json = await device.backUp();
    final before = {...device.storage.texts};
    device.voyageFights.forgetAll();
    LocalMatchStore(device.storage, slot: 'learning').forgetAll();
    final news = await device.restore(json);
    expect(news, contains('The unfinished fight of your voyage is back.'));
    expect(news, contains('Your unfinished match there is back.'));
    expect(device.storage.texts, before);
  });

  test('has one unfinished match of each mode', () async {
    final device = _Device();
    await device.play('open');
    final cubit = TableCubit(
      catalog: buildDefaultCorsairCatalog(),
      localMatches: LocalMatchStore(device.storage),
    );
    await cubit.startBothSides(
      firstDeck: buildStarterDeck(.red),
      secondDeck: buildStarterDeck(.blue),
      firstHandle: 'Red',
      secondHandle: 'Blue',
    );
    await cubit.close();
    final json = await device.backUp();
    expect(device.describe(json), contains('2 unfinished matches'));
    final fresh = _Device();
    expect(
      await fresh.restore(json),
      contains('2 unfinished matches are back.'),
    );
    final kept = LocalMatchStore(fresh.storage).load(.bothSides)!;
    expect(kept.p2Handle, 'Blue');
  });

  test('has the paths of the built-in cards and of others', () async {
    final storage = MemoryAppStorage();
    final progress = LearningProgress(
      paths: {'red': PathProgress(stepsWon: 1, matches: 1)},
    );
    LearningStore(storage).save(progress);
    LearningStore(storage, packId: 'own').save(progress);
    final part = LearningBackup(storage, packId: 'own');
    final json = (await part.backUp()).valueOrNull!;
    expect(part.describe(json), 'Learning Path: 2 steps done');
    final fresh = MemoryAppStorage();
    await LearningBackup(fresh, packId: null).restore(json);
    expect(fresh.texts, storage.texts);
  });

  test('what is damaged does not take along what is beside it', () async {
    final old = _Device();
    await old.fill();
    final json = await old.backUp();
    (json['voyage']! as Map<String, Object?>)['run'] = 3;
    (json['learning']! as Map<String, Object?>)['match'] = 'x';
    final open = json['unfinished']! as Map<String, Object?>;
    open['goldfish'] = {'mode': 'goldfish'};
    final news = await _Device().restore(json);
    expect(news.take(11), [
      'What you reached on your voyages is back.',
      'Voyage: a part of it is damaged in the backup.',
      'Your best result in the arena is back.',
      'The arena run that was under way is back.',
      'The tournament against bots is back.',
      'Your progress on the Learning Path is back.',
      'Learning Path: a part of it is damaged in the backup.',
      '6 past matches are back.',
      '1 result for your win rates is back.',
      'Flags in 1 replay are back.',
      '1 unfinished match is back.',
    ]);
    expect(news, contains('1 unfinished match is damaged.'));
  });

  test('damaged matches and decks do not take the others along', () async {
    final old = _Device();
    await old.fill();
    final json = await old.backUp();
    final matches = json['matches']! as Map<String, Object?>;
    (matches['logs']! as List<Object?>)[0] = {'format': 'other'};
    (matches['results']! as List<Object?>).add({'id': 3});
    (json['decks']! as List<Object?>).add(3);
    final news = await _Device().restore(json);
    expect(news, contains('5 past matches are back.'));
    expect(
      news,
      contains('1 past match cannot be read by this version of the app.'),
    );
    expect(news, contains('1 result for your win rates is back.'));
    expect(
      news,
      contains(startsWith('1 result for your win rates cannot be read')),
    );
    expect(news, contains('1 deck is back.'));
    expect(news, contains(startsWith('1 deck is not back.')));
  });

  test('a full device says so', () async {
    final old = _Device();
    await old.fill();
    final json = await old.backUp();
    final full = _Device()
      ..storage.isFull = true
      ..cardFiles.isFull = true;
    final news = await full.restore(json);
    expect(news.last, '1 picture of cards found no room on this device.');
    expect(news.where((line) => line.contains('back')), [
      startsWith('1 deck is not back.'),
      startsWith('Your card lists are not back.'),
    ]);
    expect(full.storage.texts, isEmpty);
  });

  test('says when the decks cannot be read', () async {
    final decks = FakeDeckRepository(
      listError: ApiError(code: .internalError, message: 'No answer.'),
    );
    final part = DecksBackup(decks, buildDefaultCorsairCatalog());
    expect((await part.backUp()).errorOrNull, contains('No answer.'));
  });

  test('win rates count matches whose log is gone', () async {
    final old = _Device();
    await old.play('done', givesUp: true);
    old.storage.remove('match_logs');
    final json = await old.backUp();
    expect(old.describe(json), ['1 result for your win rates']);
    final fresh = _Device();
    expect(await fresh.restore(json), ['1 result for your win rates is back.']);
    expect(fresh.logs.results().single.id, old.logs.results().single.id);
    expect(await fresh.restore(json), isEmpty);
  });

  /// Opens the app at [location], and restores something of everything there.
  Future<void> restoreAt(
    WidgetTester tester,
    String location, {
    required Finder before,
  }) async {
    final old = _Device();
    await tester.runAsync(old.fill);
    final json = (await tester.runAsync(old.backUp))!;
    final fresh = _Device();
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        dependencies: CorsairDependencies.offline(
          storage: fresh.storage,
          deckRepository: fresh.decks,
          cardListRepository: fresh.lists,
          matchLogs: fresh.logs,
          localMatches: LocalMatchStore(fresh.storage),
        ),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
    expect(before, findsOne);
    await tester.tap(find.byKey(const ValueKey('corsair_settings_button')));
    await tester.pumpAndSettle();
    final backup = find.byKey(const ValueKey('corsair_settings_backup'));
    await tester.ensureVisible(backup);
    await tester.pumpAndSettle();
    await tester.tap(backup);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('corsair_backup_empty')), findsOne);

    // The tests cannot choose a file, so this hands it over.
    final cubit = tester
        .element(find.byKey(const ValueKey('corsair_backup_empty')))
        .read<BackupCubit>();
    await cubit.open(
      TextFile(
        name: 'x',
        text: BackupFile(savedAt: DateTime(2026), parts: json).encode(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_backup_restore')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_backup_done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_settings_back')));
    await tester.pumpAndSettle();
  }

  testWidgets('the app shows what came back', (tester) async {
    final start = find.byKey(const ValueKey('corsair_voyage_start_0'));
    await restoreAt(tester, CorsairRoutes.voyage, before: start);
    expect(start, findsNothing);

    await tester.tap(find.byKey(const ValueKey('corsair_nav_lobby')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('corsair_continue_solo_button')),
      findsOne,
    );
    final decks = tester
        .element(find.byKey(const ValueKey('corsair_shell_scaffold')))
        .read<DeckBuilderCubit>();
    expect(
      (decks.state as DeckBuilderReady).decks.map((deck) => deck.name),
      contains('Mine'),
    );
  });

  testWidgets('also in the lobby, where the button is, too', (tester) async {
    await restoreAt(
      tester,
      CorsairRoutes.lobby,
      before: find.byKey(const ValueKey('corsair_quick_solo_button')),
    );
    expect(
      find.byKey(const ValueKey('corsair_continue_solo_button')),
      findsOne,
    );
  });

  testWidgets('also in the win rates', (tester) async {
    final empty = find.byKey(const ValueKey('corsair_results_empty'));
    await restoreAt(tester, CorsairRoutes.results, before: empty);
    expect(empty, findsNothing);
  });

  test('looks come back without the pictures that cannot', () async {
    final old = _Device();
    await old.fill();
    final kept = (await old.backUp())['looks']! as Map<String, Object?>;
    final fresh = _Device();
    final [picture] = kept['pictures']! as List<Object?>;
    final part = fresh.looksPart;
    final news = await part.restore({
      'look': kept['look'],
      'pictures': [
        {...picture! as Map<String, Object?>, 'file': '?'},
        {'id': 'hat', 'kind': 'hat', 'file': ''},
        {...picture as Map<String, Object?>, 'id': 'a/../b'},
      ],
    });
    expect(news, [
      'Your playmats, sleeves, and colors are back.',
      '3 own pictures are damaged.',
    ]);
    expect(
      fresh.looks.look,
      const PlayerLook(
        mine: SideLook(sleeve: DrawnDesign(.rays, .rose)),
        leaders: {'EX01-001': LeaderLook(arrow: .fire)},
      ),
    );

    final full = _Device();
    for (var i = 0; i < LookKind.mat.maxPictures; i++) {
      await full.looks.add(utf8.encode('$i'), .mat);
    }
    expect(await full.looksPart.restore(kept), [
      'Your playmats, sleeves, and colors are back.',
      '1 own picture left out, because you have as many as fit.',
    ]);
    expect(full.looks.look.mine.mat, isNull);
  });

  test('a picture with a damaged crop comes back whole', () async {
    final device = _Device();
    await device.looksPart.restore({
      'pictures': [
        {
          'id': 'sea',
          'kind': 'mat',
          'crop': {'x': 'left', 'zoom': -4},
          'file': base64Encode([1]),
        },
      ],
    });
    expect(device.looks.pictures, hasLength(1));
    expect(device.looks.cropOf('sea'), const PictureCrop());
  });

  test('looks that are damaged, missing, or too much are told', () async {
    final device = _Device();
    final part = device.looksPart;
    expect(await part.restore({'look': 3, 'pictures': 'none'}), [
      'Look of the table: a part of it is damaged in the backup.',
      '1 own picture is damaged.',
    ]);
    expect(await part.restore(const <String, Object?>{}), [
      'Look of the table: all of it was here.',
    ]);
    device.looks.look = const PlayerLook(isOneMat: true);
    expect(await part.restore(const <String, Object?>{}), [
      'Look of the table: what you have chosen here stays.',
    ]);
    device.looks.look = const PlayerLook();
    device.storage.isFull = true;
    expect(
      await part.restore({'look': const PlayerLook(isOneMat: true).toJson()}),
      ['This device has no room for your playmats, sleeves, and colors.'],
    );
    expect(device.looks.look, const PlayerLook());
  });

  test('own pictures of cards come back, and never replace one', () async {
    final old = _Device();
    await old.cardPictures.refresh();
    expect((await old.backUp())['cardPictures'], isNull);
    await old.cardPictures.add('EX01-001', utf8.encode('one'));
    old.cardPictures.mark('EX01-001', isMarked: true);
    await old.cardPictures.add('EX01-002', utf8.encode('two'));
    final json = (await old.backUp())['cardPictures']! as Map<String, Object?>;

    final now = _Device();
    await now.cardPictures.add('EX01-002', utf8.encode('mine'));
    final part = now.parts.whereType<CardPicturesBackup>().single;
    expect(part.describe(json), '2 pictures of cards');
    expect(await part.restore(json), [
      '1 picture of cards is back.',
      'Pictures of cards: what is here stays.',
    ]);
    expect(utf8.decode(now.cardFiles.pictures['EX01-001']!), 'one');
    expect(now.cardPictures.isMarked('EX01-001'), isTrue);
    expect(now.cardPictures.isMarked('EX01-002'), isFalse);
    expect(utf8.decode(now.cardFiles.pictures['EX01-002']!), 'mine');

    now.cardFiles.isFull = true;
    expect(
      await part.restore({
        'pictures': [
          {
            'card': 'EX01-003',
            'file': base64Encode([1]),
          },
          {
            'card': '../../EX01-004',
            'file': base64Encode([1]),
          },
          {'card': 'EX01-005', 'file': '?'},
          7,
        ],
      }),
      [
        '1 picture of cards found no room on this device.',
        '3 pictures of cards are damaged.',
      ],
    );
    expect(part.describe({...json, 'left': 4}), contains('without 4 more'));
    for (final left in [1, 4]) {
      expect(
        part.describe({'pictures': <Object?>[], 'left': left}),
        'No pictures of cards: $left did not fit',
      );
    }
  });
}
