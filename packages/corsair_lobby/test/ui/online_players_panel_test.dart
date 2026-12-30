import 'package:corsair_lobby/src/ui/online_players_panel.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

const _longest = 'Wwwwwwwwwwwwwwwwwwwwwwww';

const _players = [
  OnlinePlayerDto(accountId: 'a', handle: 'Ana', place: .lobby, isYou: true),
  OnlinePlayerDto(
    accountId: 'b',
    handle: _longest,
    place: .table,
    opponentHandle: _longest,
  ),
  OnlinePlayerDto(accountId: 'c', handle: 'Cleo', place: .voyage),
  // Two without a name of their own.
  OnlinePlayerDto(accountId: 'd', handle: 'Player', place: .other),
  OnlinePlayerDto(accountId: 'e', handle: 'Player', place: .table),
];

void main() {
  setUpAll(loadRealmFonts);

  Future<void> pump(
    WidgetTester tester, {
    double width = 1000,
    double textScale = 1,
    Brightness brightness = .light,
    RealmFinish finish = .ink,
    int seed = 0xFFE8261C,
    List<OnlinePlayerDto> players = _players,
  }) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RealmApp(
        key: UniqueKey(),
        title: 'Example',
        branding: AppBranding(name: 'Example', primaryColorArgb: seed),
        brightness: brightness,
        finish: finish,
        home: RealmPage(
          child: Align(
            alignment: .topLeft,
            child: OnlinePlayersPanel(players: players),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('says who is there and what they do', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    expect(find.text('5 players'), findsOneWidget);
    expect(find.text('Ana (you)'), findsOneWidget);
    expect(find.text('Playing $_longest'), findsOneWidget);
    expect(find.bySemanticsLabel('Cleo\nOn a Voyage'), findsOneWidget);
    expect(find.text('At an online table'), findsOneWidget);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await pump(tester, players: [_players.first]);
    expect(find.text('1 player'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('fits at every width, with large text, in every look', (
    tester,
  ) async {
    for (final width in [320.0, 390.0, 844.0, 1920.0]) {
      for (final textScale in [1.0, 2.0]) {
        for (final (brightness, finish, seed) in const [
          (Brightness.light, RealmFinish.ink, 0xFFE8261C),
          (Brightness.dark, RealmFinish.ink, 0xFF0E6BA8),
          (Brightness.light, RealmFinish.leaf, 0xFF0E6BA8),
          (Brightness.dark, RealmFinish.leaf, 0xFFE8261C),
        ]) {
          await pump(
            tester,
            width: width,
            textScale: textScale,
            brightness: brightness,
            finish: finish,
            seed: seed,
          );
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  test('each place has words of its own', () {
    final words = {
      for (final place in PlayerPlace.values)
        onlinePlayerActivity(
          OnlinePlayerDto(accountId: 'a', handle: 'Ana', place: place),
        ),
    };
    expect(words, hasLength(PlayerPlace.values.length));
  });
}
