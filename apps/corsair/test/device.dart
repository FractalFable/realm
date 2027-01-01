import 'dart:convert';

import 'package:corsair/src/backup_parts.dart';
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
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// Without an account or a server, as on the player's own computer.
class Device {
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
