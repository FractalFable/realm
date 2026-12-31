import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  testWidgets('a battle has the arrow of the side that attacks', (
    tester,
  ) async {
    final catalog = buildStarterCatalog();
    final start = GameEngine(catalog)
        .createMatch(
          matchId: 'arrow',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!;
    final repo = FakeMatchSessionRepository();
    addTearDown(repo.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repo);
    addTearDown(cubit.close);
    final looks = PlayerLooks(MemoryAppStorage())
      ..look = const PlayerLook(
        arrow: .brush,
        arrowColor: .blue,
        // Only for the bot.
        theirArrow: .ray,
        theirArrowColor: .pink,
      );
    addTearDown(looks.dispose);
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await cubit.joinOnlineMatch(matchId: 'arrow');
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: RealmApp(
          title: 'Example Realm',
          branding: AppBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          home: BlocProvider.value(
            value: cubit,
            child: const GameTableScreen(),
          ),
        ),
      ),
    );
    Future<void> attack(PlayerSeat attacker, {required PlayerSeat seenBy}) {
      String leader(PlayerSeat seat) =>
          (seat == .p1 ? start.p1 : start.p2).leader.instanceId;
      repo.emit(
        MatchSnapshotMessage(
          state: projectGameState(
            start.copyWith(
              activePlayer: attacker,
              phase: .main,
              clearPrompt: true,
              battle: ActiveBattle(
                attackerSeat: attacker,
                attackerInstanceId: leader(attacker),
                defenderSeat: attacker.opponent,
                targetInstanceId: leader(attacker.opponent),
                step: .counter,
              ),
            ),
            seenBy == .p1 ? .p1 : .p2,
          ),
          p1Handle: 'Alpha',
          p2Handle: 'Beta',
        ),
      );
      return tester.pump().then((_) => tester.pump());
    }

    (ArrowStyle, ArrowColor) seen() {
      final painter = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<AttackArrowPainter>()
          .single;
      return (painter.style, painter.color);
    }

    // It is about who sits at the bottom, not about the seat.
    for (final seenBy in PlayerSeat.values) {
      repo.emit(
        MatchLooksMessage(
          looks: {
            seenBy.opponent: const MatchLook(
              arrow: 'fire',
              arrowColor: 'green',
            ),
          },
        ),
      );
      await attack(seenBy, seenBy: seenBy);
      expect(seen(), (ArrowStyle.brush, ArrowColor.blue), reason: '$seenBy');
      await attack(seenBy.opponent, seenBy: seenBy);
      expect(seen(), (ArrowStyle.fire, ArrowColor.green), reason: '$seenBy');
    }
    repo.emit(const MatchLooksMessage(looks: {}));
    await tester.pump();
    await tester.pump();
    expect(seen(), (ArrowStyle.map, ArrowColor.red));
  });
}
