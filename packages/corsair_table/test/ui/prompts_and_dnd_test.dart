import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  late CardCatalog catalog;
  late DeckList redDeck;
  late DeckList blueDeck;

  setUp(() {
    catalog = buildStarterCatalog();
    redDeck = buildStarterDeck(.red);
    blueDeck = buildStarterDeck(.blue);
  });

  Future<void> pumpTable(
    WidgetTester tester,
    TableCubit cubit, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(1280, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> startTurn3Goldfish(TableCubit cubit) async {
    await cubit.startGoldfish(playerDeck: redDeck);
    while (cubit.state is TableActive &&
        (cubit.state as TableActive).projectedState.pendingPrompt != null) {
      final prompt =
          ((cubit.state as TableActive).projectedState.pendingPrompt!
                  as VisiblePrompt)
              .prompt;
      if (prompt is ChooseTurnOrderPrompt) {
        await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      } else if (prompt is MulliganPrompt) {
        await cubit.submitAction(const MulliganAction(keepHand: true));
      }
    }
    await cubit
        .endTurn(); // Turn 1 -> Turn 2 (goldfish passes) -> Turn 3 (3 Energy).
  }

  testWidgets(
    'prompt banner shows step title, instructions, and chosen vs required count',
    (tester) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'prompt-test');

      final engine = GameEngine(catalog);
      final initial = engine
          .createMatch(
            matchId: 'prompt-test',
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 5,
          )
          .valueOrNull!;
      final p1LeaderId = initial.p1.leader.instanceId;
      final p2LeaderId = initial.p2.leader.instanceId;
      final withMultiPrompt = initial.copyWith(
        pendingPrompt: SelectTargetsPrompt(
          player: .p1,
          sourceInstanceId: p1LeaderId,
          abilityId: 'test_ability',
          candidateInstanceIds: [p1LeaderId, p2LeaderId],
          minTargets: 2,
          maxTargets: 2,
          pendingEffect: const RestTargetEffect(
            target: TargetFilter(owner: .any, zone: .leaderOrCharacter),
            maxTargets: 2,
          ),
        ),
      );

      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(withMultiPrompt, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await pumpTable(tester, cubit);

      expect(_key('corsair_prompt_step_title'), findsOneWidget);
      expect(find.text('Target Selection'), findsOneWidget);
      expect(_key('corsair_prompt_instructions'), findsOneWidget);
      expect(find.text('Chosen: 0 / 2'), findsOneWidget);

      await tester.tap(_key('corsair_target_$p1LeaderId'));
      await tester.pumpAndSettle();
      expect(find.text('Chosen: 1 / 2'), findsOneWidget);

      await tester.tap(_key('corsair_target_$p2LeaderId'));
      await tester.pumpAndSettle();
      expect(find.text('Chosen: 2 / 2'), findsOneWidget);
      expect(find.text('Confirm (2/2)'), findsOneWidget);
    },
  );

  testWidgets('computes exact legal hints for active Main Phase', (
    tester,
  ) async {
    final cubit = TableCubit(catalog: catalog);
    addTearDown(cubit.close);
    await startTurn3Goldfish(cubit);
    await pumpTable(tester, cubit);

    final active = cubit.state as TableActive;
    final hints = active.legalHints!;
    expect(
      hints.energyTargetIds,
      contains(active.bottomBoard.leader.instanceId),
    );
    expect(
      hints.attackTargetsByAttacker.keys,
      contains(active.bottomBoard.leader.instanceId),
    );
    expect(
      hints.attackTargetsByAttacker[active.bottomBoard.leader.instanceId],
      contains(active.topBoard.leader.instanceId),
    );
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets(
      'renders prompt headers cleanly (${brightness.name}, 0x${seed.toRadixString(16)}, $size)',
      (tester) async {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);
        await cubit.startGoldfish(playerDeck: redDeck);
        await pumpTable(
          tester,
          cubit,
          brightness: brightness,
          seed: seed,
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(_key('corsair_prompt_step_title'), findsOneWidget);
        expect(_key('corsair_prompt_instructions'), findsOneWidget);
      },
    );
  }
}
