import 'package:corsair/src/corsair_app.dart';
import 'package:corsair/src/mode_match.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_learning/corsair_learning.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  late MemoryAppStorage storage;

  setUp(() => storage = MemoryAppStorage());

  Finder byName(String name) => find.byKey(ValueKey(name));

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(byName(name));
    await tester.pumpAndSettle();
    await tester.tap(byName(name));
    await tester.pumpAndSettle();
  }

  /// Opens the app as if the page was loaded, with what the device kept.
  Future<void> open(WidgetTester tester, {String? at}) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      CorsairApp(
        key: UniqueKey(),
        dependencies: CorsairDependencies.offline(storage: storage),
        initialLocation: at,
      ),
    );
    await tester.pumpAndSettle();
  }

  PathProgress red() => LearningStore(storage).load()['red'];

  TableActive table(WidgetTester tester) =>
      tester.element(find.byType(GameTableScreen)).read<TableCubit>().state
          as TableActive;

  Future<void> concede(WidgetTester tester) async {
    await tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>()
        .concede();
    await tester.pumpAndSettle();
  }

  testWidgets('from the lobby to the first match, and back after a loss', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'corsair_mode_learn_button');
    await tap(tester, 'corsair_learning_choose_red');
    await tap(tester, 'corsair_learning_play');

    expect(table(tester).projectedState.p1.leader.cardId, 'EX01-001');
    expect(table(tester).topHandle, startsWith('Captain Lyra'));
    final board = table(tester).bottomBoard;
    expect(board.deckCount + board.handCount + board.lifeCount, 30);

    await concede(tester);
    expect(red().losses, 1);
    await tap(tester, 'corsair_back');
    expect(find.text('Not this time'), findsOneWidget);
    expect(find.text('Play the match'), findsOneWidget);
  });

  testWidgets('an unfinished match goes on, also after a reload', (
    tester,
  ) async {
    LearningStore(storage).save(LearningProgress(pathId: 'red'));
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_play');
    final before = table(tester).projectedState;

    await open(tester, at: CorsairRoutes.learnMatch);
    expect(table(tester).projectedState.bottomHand, before.bottomHand);

    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_play');
    expect(table(tester).projectedState.bottomHand, before.bottomHand);

    await concede(tester);
    expect(red().losses, 1);
    expect(unfinishedModeMatch(storage, 'learning'), isNull);
    // Loading the page after the end starts no match that nobody asked for.
    await open(tester, at: CorsairRoutes.learnMatch);
    expect(find.byType(LearningScreen), findsOneWidget);
    expect(red().losses, 1);
  });

  testWidgets('a match without a chosen Leader leads to the choice', (
    tester,
  ) async {
    await open(tester, at: CorsairRoutes.learnMatch);
    expect(byName('corsair_learning_choose_blue'), findsOneWidget);
  });

  testWidgets('help gives more cards, and a normal solo match stays apart', (
    tester,
  ) async {
    LearningStore(storage).save(
      LearningProgress(pathId: 'red', paths: {'red': PathProgress(losses: 2)}),
    );
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_help');
    await tap(tester, 'corsair_learning_play');
    // The usual hand follows once it is clear who begins, which is by chance.
    expect(
      table(tester).projectedState.bottomHand,
      anyOf(helpCards, helpCards + 5),
    );
    expect(LocalMatchStore(storage).load(.soloBot), isNull);
  });

  testWidgets('a complete deck goes into the saved decks', (tester) async {
    LearningStore(storage).save(
      LearningProgress(
        pathId: 'red',
        paths: {'red': PathProgress(stepsWon: 9)},
      ),
    );
    await open(tester, at: CorsairRoutes.learn);
    await tap(tester, 'corsair_learning_save_deck');
    expect(find.textContaining('is in your decks'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a mode hears of the end of a match once', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final results = <bool>[];
    await tester.pumpWidget(
      RealmApp(
        title: 'Test',
        branding: defaultCorsairBranding(),
        home: ModeMatchScreen(
          match: ModeMatch(
            name: 'fight-1',
            slot: 'test',
            catalog: buildDefaultCorsairCatalog(),
            deck: buildStarterDeck(.red),
            opponentDeck: buildStarterDeck(.blue),
            opponentName: 'Rival',
            difficulty: .novice,
            terms: .standard,
          ),
          storage: storage,
          playerHandle: 'You',
          onEnded: (_, {required won}) => results.add(won),
          onLeave: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(unfinishedModeMatch(storage, 'test'), isNotNull);
    await concede(tester);
    final cubit = tester
        .element(find.byType(GameTableScreen))
        .read<TableCubit>();
    // Watching it again ends with the same final state.
    await cubit.loadReplay(record: cubit.localReplayRecord!);
    await tester.pumpAndSettle();
    expect(results, [false]);
  });
}

extension on ProjectedGameState {
  int get bottomHand => p1.handCount;
}
