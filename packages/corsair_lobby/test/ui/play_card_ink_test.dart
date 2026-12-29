import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lobby/src/ui/lobby_scenes.dart';
import 'package:corsair_lobby/src/ui/play_card.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

void main() {
  setUpAll(loadRealmFonts);

  Future<void> pump(WidgetTester tester, Widget child, double width) async {
    await tester.binding.setSurfaceSize(Size(width, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        key: ValueKey(width),
        title: 'Example',
        branding: AppBranding(name: 'Example', primaryColorArgb: 0xFFE8261C),
        brightness: .dark,
        finish: .ink,
        home: Align(alignment: .topLeft, child: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final width in const [680.0, 730.0, 940.0, 990.0, 1300.0]) {
    testWidgets('the links of the deck stay on the slab at $width', (
      tester,
    ) async {
      await pump(
        tester,
        PlayHero(
          deck: null,
          leader: null,
          words: const GameWords(),
          art: null,
          isNarrow: false,
          minHeight: 400,
          notice: const Text('You have no deck that is ready to play yet.'),
          actions: const [],
          links: Wrap(
            children: [
              for (final label in ['Change Deck', 'Deck Builder', 'Win Rates'])
                RealmButton.quiet(
                  onPressed: () {},
                  icon: const Icon(RealmIcons.leaf),
                  child: Text(label),
                ),
            ],
          ),
        ),
        width,
      );
      for (final label in ['Change Deck', 'Deck Builder', 'Win Rates']) {
        expect(
          tester.getRect(find.text(label)).right,
          lessThanOrEqualTo(PlayHero.slabEnd(width)),
          reason: label,
        );
      }
    });
  }

  testWidgets('a long name fits on a narrow tile', (tester) async {
    await pump(
      tester,
      SizedBox(
        width: 256,
        height: 260,
        child: ModeTile(
          name: 'corsair_mode_both_sides_button',
          scene: LobbyScene.values.first,
          label: 'Continue Both Sides',
          hint: 'Pick two decks and play against yourself.',
          pictureHeight: 160,
          onOpen: () {},
        ),
      ),
      256,
    );
    final tile = tester.getRect(find.byType(ModeTile));
    final title = tester.getRect(find.byType(InkTitle));
    expect(title.left, greaterThanOrEqualTo(tile.left));
    expect(title.right, lessThanOrEqualTo(tile.right));
  });
}
