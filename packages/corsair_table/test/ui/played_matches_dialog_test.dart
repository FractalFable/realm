import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final catalog = buildDefaultCorsairCatalog();

  /// A match that the player gave up at once.
  Future<void> play(MatchLogStore logs, {CardColor color = .red}) async {
    final cubit = TableCubit(catalog: catalog, matchLogs: logs);
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(color),
      matchId: 'match-${color.name}',
    );
    await cubit.concede();
    await cubit.close();
  }

  Future<List<MatchRecord?>> open(
    WidgetTester tester,
    MatchLogStore logs, {
    CardCatalog? cards,
    Size size = const Size(1280, 800),
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
  }) async {
    final cubit = TableCubit(catalog: cards ?? catalog, matchLogs: logs);
    addTearDown(cubit.close);
    final chosen = <MatchRecord?>[];
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        brightness: brightness,
        home: Builder(
          builder: (context) => Center(
            child: RealmButton(
              onPressed: () async => chosen.add(
                await showPlayedMatchesDialog(context, cubit: cubit),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return chosen;
  }

  for (final (size, brightness, color) in const [
    (Size(1280, 800), Brightness.light, 0xFF6B2D5C),
    (Size(360, 640), Brightness.dark, 0xFF1D4ED8),
  ]) {
    testWidgets('gives the chosen match, the newest first ($size)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final logs = MatchLogStore(MemoryAppStorage());
      await play(logs);
      await play(logs, color: .blue);
      final chosen = await open(
        tester,
        logs,
        size: size,
        brightness: brightness,
        color: color,
      );
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

      String leader(CardColor color) =>
          catalog.require(buildStarterDeck(color).leaderId).nameWithId;
      final (red, blue) = (
        find.text('Lost with ${leader(.red)}'),
        find.text('Lost with ${leader(.blue)}'),
      );
      expect(tester.getTopLeft(blue).dy, lessThan(tester.getTopLeft(red).dy));
      expect(_key('corsair_played_matches_changed'), findsNothing);

      await tester.tap(red);
      await tester.pumpAndSettle();
      expect(chosen.single!.record.matchId, 'match-red');
      handle.dispose();
    });
  }

  testWidgets('leaves out what cannot be reviewed', (tester) async {
    final logs = MatchLogStore(MemoryAppStorage());
    // The bot's deck has cards that the other catalog lacks.
    final cubit = TableCubit(catalog: catalog, matchLogs: logs);
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      botDeck: buildEx02StarterDeck(),
      matchId: 'gone',
    );
    await cubit.concede();
    // Not finished, and without an opponent.
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      matchId: 'open',
    );
    expect(cubit.markMoment(), isTrue);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await cubit.concede();
    await cubit.close();
    expect(logs.ids, hasLength(3));

    final chosen = await open(tester, logs, cards: buildStarterCatalog());
    expect(_key('corsair_played_matches_empty'), findsOneWidget);
    expect(find.textContaining('1 other match is not here'), findsOneWidget);
    await tester.tap(_key('corsair_played_matches_close'));
    await tester.pumpAndSettle();
    expect(chosen, [null]);
  });

  testWidgets('has the matches of a mode with a slot of its own', (
    tester,
  ) async {
    final storage = MemoryAppStorage();
    final logs = MatchLogStore(storage);
    final cubit = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage, slot: 'learning'),
      matchLogs: logs,
    );
    await cubit.startSoloBot(
      playerDeck: buildStarterDeck(.red),
      matchId: 'lesson',
    );
    await cubit.concede();
    await cubit.close();
    expect(logs.load(logs.ids.single)!.mode, 'learning');
    await open(tester, logs);
    expect(find.textContaining('Lost with '), findsOneWidget);
  });

  testWidgets('names both sides of a match that one player had', (
    tester,
  ) async {
    final logs = MatchLogStore(MemoryAppStorage());
    final cubit = TableCubit(catalog: catalog, matchLogs: logs);
    await cubit.startBothSides(
      firstDeck: buildStarterDeck(.red),
      secondDeck: buildStarterDeck(.blue),
      firstHandle: 'Red',
      secondHandle: 'Blue',
    );
    final loser = (cubit.state as TableActive).bottomSeat;
    await cubit.concede();
    await cubit.close();
    await open(tester, logs);
    final [red, blue] = [
      for (final color in const [CardColor.red, CardColor.blue])
        catalog.require(buildStarterDeck(color).leaderId).nameWithId,
    ];
    expect(find.text('Both sides: $red against $blue'), findsOneWidget);
    expect(
      find.textContaining(loser == .p1 ? 'Blue won' : 'Red won'),
      findsOneWidget,
    );
  });

  testWidgets('a match that breaks the rules engine hides no other', (
    tester,
  ) async {
    final logs = MatchLogStore(MemoryAppStorage());
    await play(logs);
    await play(logs, color: .blue);
    await open(tester, _BrokenNewest(logs));
    expect(find.textContaining('Lost with '), findsOneWidget);
    expect(find.textContaining('1 other match is not here'), findsOneWidget);
  });

  testWidgets('says so when nothing was played', (tester) async {
    await open(tester, MatchLogStore(MemoryAppStorage()));
    expect(_key('corsair_played_matches_empty'), findsOneWidget);
  });
}

/// Its newest match fails when it is played again.
class _BrokenNewest implements MatchLogStore {
  _BrokenNewest(this._logs);

  final MatchLogStore _logs;

  @override
  List<String> get ids => _logs.ids;

  @override
  MatchRecord? load(String id) =>
      id == ids.last ? _BrokenMatch(_logs.load(id)!) : _logs.load(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BrokenMatch implements MatchRecord {
  _BrokenMatch(this._match);

  final MatchRecord _match;

  @override
  MatchResult? get result => _match.result;

  @override
  String get mode => _match.mode;

  @override
  bool goesTheSameWith(CardCatalog catalog) => throw StateError('broken');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
