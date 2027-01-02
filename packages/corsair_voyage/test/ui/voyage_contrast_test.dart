import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../runs.dart';

/// In a file of its own because it must not load the real fonts. Their thin
/// letters are mostly edges at this size, which the guideline takes for the
/// color of the text. The letters of the test font are solid.
void main() {
  final engine = VoyageEngine(buildDefaultCorsairCatalog());
  final runs = runsAtEveryStop(engine);

  Future<void> pump(
    WidgetTester tester,
    VoyageRun? run,
    Brightness brightness,
    int brand, [
    VoyageProgress? progress,
  ]) async {
    tester.view.physicalSize = const Size(1000, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = MemoryAppStorage();
    if (run != null) {
      VoyageStore(storage).save(run);
    }
    if (progress != null) {
      VoyageStore(storage).saveProgress(progress);
    }
    final cubit = VoyageCubit(
      engine: engine,
      store: VoyageStore(storage),
      newSeed: () => 7,
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      RealmApp(
        key: UniqueKey(),
        title: 'Test',
        branding: AppBranding(name: 'Test', primaryColorArgb: brand),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: VoyageScreen(
              cardBuilder: (card) => const SizedBox(height: 80),
              smallCardBuilder: (card) => const SizedBox(height: 80),
              onFight: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (brightness, brand) in const [
    (Brightness.light, 0xFF1D4ED8),
    (Brightness.light, 0xFFF59E0B),
    (Brightness.dark, 0xFF1D4ED8),
    (Brightness.dark, 0xFFF59E0B),
  ]) {
    testWidgets('all text can be read: $brightness $brand', (tester) async {
      final handle = tester.ensureSemantics();
      for (final run in [
        null,
        ...runs.values,
        ...survivalRuns(engine).values,
      ]) {
        await pump(tester, run, brightness, brand);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      for (final run in [null, beatenBoss(engine)]) {
        await pump(tester, run, brightness, brand, muchProgress(engine));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      final harbor = withRemovable(engine, runs[AtHarbor]!.copyWith(lives: 2));
      for (final buttons in pagesForDeck(engine, harbor)) {
        await pump(tester, harbor, brightness, brand);
        for (final button in buttons) {
          await tester.tap(find.byKey(ValueKey(button)));
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }
      }
      handle.dispose();
    });
  }
}
