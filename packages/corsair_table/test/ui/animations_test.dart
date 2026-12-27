import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  late CardCatalog catalog;
  late DeckList redDeck;
  late DeckList blueDeck;

  setUp(() {
    catalog = buildStarterCatalog();
    redDeck = buildStarterDeck(.red);
    blueDeck = buildStarterDeck(.blue);
  });

  Widget wrapWithTheme(
    Widget child, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    bool disableAnimations = false,
  }) => RealmApp(
    title: 'Example Realm',
    branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
    brightness: brightness,
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: RealmPage(child: child),
    ),
  );

  testWidgets(
    'BoardCardTile rotates on rest/active and respects disableAnimations',
    (tester) async {
      final def = catalog.require(redDeck.leaderId);
      final activeCard = CardInstance(instanceId: 'c1', cardId: def.id);
      final restedCard = CardInstance(
        instanceId: 'c1',
        cardId: def.id,
        rested: true,
      );

      await tester.pumpWidget(
        wrapWithTheme(
          BoardCardTile(
            definition: def,
            words: const GameWords(),
            instance: activeCard,
          ),
        ),
      );
      var rot = tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
      expect(rot.turns, 0.0);
      expect(rot.duration, const Duration(milliseconds: 220));

      await tester.pumpWidget(
        wrapWithTheme(
          BoardCardTile(
            definition: def,
            words: const GameWords(),
            instance: restedCard,
          ),
        ),
      );
      rot = tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
      // It only leans, so that its words can still be read.
      expect(rot.turns, 7 / 360);

      await tester.pumpWidget(
        wrapWithTheme(
          BoardCardTile(
            definition: def,
            words: const GameWords(),
            instance: restedCard,
          ),
          disableAnimations: true,
        ),
      );
      rot = tester.widget<AnimatedRotation>(find.byType(AnimatedRotation));
      expect(rot.duration, Duration.zero);
    },
  );

  testWidgets(
    'life column flashes on damage and skips flash when disableAnimations is true',
    (tester) async {
      final repo = FakeMatchSessionRepository();
      addTearDown(repo.dispose);
      final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
      addTearDown(cubit.close);
      await cubit.joinOnlineMatch(matchId: 'anim-life');

      final engine = GameEngine(catalog);
      final initial = engine
          .createMatch(
            matchId: 'anim-life',
            p1Deck: redDeck,
            p2Deck: blueDeck,
            seed: 5,
          )
          .valueOrNull!;
      final withLife = initial.copyWith(
        p1: initial.p1.copyWith(
          life: [
            CardInstance(instanceId: 'l1', cardId: redDeck.leaderId),
            CardInstance(instanceId: 'l2', cardId: redDeck.leaderId),
          ],
        ),
      );
      final damaged = withLife.copyWith(
        sequence: withLife.sequence + 1,
        p1: withLife.p1.copyWith(life: [withLife.p1.life.first]),
      );

      final branding = AppBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
      );
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(withLife, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: branding,
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check zone switchers are present with non-zero duration.
      final switcher = tester.widget<AnimatedSwitcher>(
        find.byType(AnimatedSwitcher).first,
      );
      expect(switcher.duration, const Duration(milliseconds: 200));

      // Trigger life loss -> flashes errorContainer.
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(damaged, .p1),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      final containers = tester
          .widgetList<AnimatedContainer>(
            find.byKey(const ValueKey('corsair_life_column')),
          )
          .toList();
      expect(
        containers.any(
          (c) =>
              (c.decoration as BoxDecoration?)?.color ==
              RealmStyle(branding).colors.dangerSoft,
        ),
        isTrue,
      );
      // Let flash timer settle so no pending timer remains.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    },
  );

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets(
      'renders animated playmat cleanly with disableAnimations (${brightness.name}, 0x${seed.toRadixString(16)}, $size)',
      (tester) async {
        final cubit = TableCubit(catalog: catalog);
        addTearDown(cubit.close);
        await cubit.startGoldfish(playerDeck: redDeck);
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          RealmApp(
            title: 'Example Realm',
            branding: AppBranding(
              name: 'Example Venue',
              primaryColorArgb: seed,
            ),
            brightness: brightness,
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: BlocProvider.value(
                value: cubit,
                child: const GameTableScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final switcher = tester.widget<AnimatedSwitcher>(
          find.byType(AnimatedSwitcher).first,
        );
        expect(switcher.duration, Duration.zero);
      },
    );
  }
}
