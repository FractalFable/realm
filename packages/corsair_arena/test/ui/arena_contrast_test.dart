import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_core/corsair_core.dart';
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
  final engine = ArenaEngine(buildDefaultCorsairCatalog());

  Future<void> pump(
    WidgetTester tester,
    ArenaRun? run,
    Brightness brightness,
    int brand,
  ) async {
    tester.view.physicalSize = const Size(1000, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = MemoryAppStorage();
    if (run != null) {
      ArenaStore(storage).save(run);
    }
    final cubit = ArenaCubit(
      engine: engine,
      store: ArenaStore(storage),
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
            child: ArenaScreen(
              cardBuilder: (card) => const SizedBox(height: 80),
              smallCardBuilder: (card) => const SizedBox(height: 80),
              onPlay: (_) {},
              onSaveDeck: (_) async => true,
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
      final runs = runsForEachPage(engine);
      for (final run in runs.values) {
        await pump(tester, run, brightness, brand);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      for (final (run, button) in [
        (runs['a match'], 'corsair_arena_deck'),
        (runs['a match'], 'corsair_arena_end'),
        (runs['trades after a win'], 'corsair_arena_take_0'),
      ]) {
        await pump(tester, run, brightness, brand);
        await tester.tap(find.byKey(ValueKey(button)));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
      handle.dispose();
    });
  }
}
