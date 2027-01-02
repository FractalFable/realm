import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _pumpTile(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = .light,
  int seed = 0xFF6B2D5C,
  Size size = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // With the shield, so that all signs there can be are on the card.
  final looks = PlayerLooks(MemoryAppStorage())
    ..look = const PlayerLook(showsBlockSign: true);
  addTearDown(looks.dispose);
  await tester.pumpWidget(
    LookScope(
      looks: looks,
      child: RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(child: Center(child: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // Whether they fit depends on the letters.
  setUpAll(loadRealmFonts);

  for (final attributes in <Set<CardAttribute>>[
    {.wisdom},
    {.slash, .strike},
  ]) {
    testWidgets('has the signs of $attributes at every size', (tester) async {
      CardDefinition card(Set<CardAttribute> attributes) => CardDefinition(
        id: 'TEST-003',
        name: 'Example Scholar',
        type: .character,
        colors: const {.yellow},
        cost: 4,
        power: 9000,
        counter: 1000,
        attributes: attributes,
      );
      Rect rect(String name) => tester.getRect(_key('corsair_tile_$name'));
      Future<void> pump(
        Set<CardAttribute> attributes,
        double width, {
        bool inPlay = true,
        int power = 12000,
        int cost = 10,
      }) => _pumpTile(
        tester,
        BoardCardTile(
          definition: card(attributes),
          words: const GameWords(),
          width: width,
          inPlay: inPlay,
          effectiveCost: cost,
          effectivePower: power,
          instance: inPlay
              ? CardInstance(
                  instanceId: 'a',
                  cardId: 'TEST-003',
                  attachedEnergy: 3,
                )
              : null,
          isBlocker: true,
          artBuilder: (_, _, _) => const SizedBox.expand(),
        ),
        size: const Size(800, 900),
      );
      for (final width in [56.0, 92.0, 150.0, 170.0, 240.0]) {
        for (final (inPlay, power, cost) in [
          (true, 12000, 10),
          (false, 12000, 10),
          (true, 12000, 4),
          (true, 7000, 4),
          (true, 7000, 10),
          (true, 7000, 3),
          (true, 9000, 10),
          (true, 9000, 4),
        ]) {
          await pump(const {}, width, inPlay: inPlay, power: power, cost: cost);
          final costPlace = rect('cost_pill');
          await pump(
            attributes,
            width,
            inPlay: inPlay,
            power: power,
            cost: cost,
          );
          expect(tester.takeException(), isNull);
          // Nothing else gets smaller for them.
          expect(
            rect('cost_pill'),
            costPlace,
            reason: '$width, $inPlay, $power, $cost',
          );
          final tile = tester.getRect(find.byType(BoardCardTile));
          for (final attribute in attributes) {
            final sign = rect('attribute_${attribute.name}');
            expect(tile.expandToInclude(sign), tile);
            expect(sign.width, greaterThan(8), reason: '$width');
            expect(
              sign.overlaps(rect('shield')),
              isFalse,
              reason: '$width, $inPlay, $power, $cost',
            );
            expect(
              sign.overlaps(costPlace),
              isFalse,
              reason: '$width, $inPlay, $power, $cost',
            );
            if (inPlay) {
              expect(
                sign.overlaps(rect('energy_pill')),
                isFalse,
                reason: '$width, $inPlay, $power, $cost',
              );
            }
          }
        }
      }
      expect(
        tester.getSemantics(find.byType(BoardCardTile)).label,
        contains(
          CardAttribute.values
              .where(attributes.contains)
              .map((attribute) => attribute.name)
              .join(', '),
        ),
      );
    });
  }

  CardDefinition fighter(Set<CardAttribute> attributes) => CardDefinition(
    id: 'TEST-004',
    name: 'Example Duelist',
    type: .character,
    colors: const {.red},
    cost: 4,
    power: 5000,
    attributes: attributes,
  );
  const two = <CardAttribute>{.slash, .strike};

  testWidgets('leaves the upgrades of a large card their room', (tester) async {
    final rally = standardUpgrades.firstWhere((one) => one.id == 'rally');
    for (final width in [160.0, 240.0, 435.0]) {
      Future<double> heightWith(Set<CardAttribute> attributes) async {
        await _pumpTile(
          tester,
          LargeCard(
            definition: upgradedCard(fighter(attributes), [rally]),
            words: const GameWords(),
            width: width,
          ),
          size: const Size(800, 900),
        );
        return tester.getRect(find.text(rally.text)).height;
      }

      final alone = await heightWith(const {});
      expect(await heightWith(two), greaterThan(alone * 0.85));
    }
  });

  testWidgets('leaves a new keyword large enough to read', (tester) async {
    for (final width in [92.0, 190.0]) {
      for (final energy in [0, 3]) {
        Future<double> heightWith(Set<CardAttribute> attributes) async {
          await _pumpTile(
            tester,
            BoardCardTile(
              definition: fighter(attributes),
              words: const GameWords(),
              width: width,
              inPlay: true,
              grantedKeywords: const {.blocker},
              instance: CardInstance(
                instanceId: 'a',
                cardId: 'TEST-004',
                attachedEnergy: energy,
              ),
              artBuilder: (_, _, _) => const SizedBox.expand(),
            ),
          );
          return tester.getRect(_key('corsair_granted_keyword_blocker')).height;
        }

        final alone = await heightWith(const {});
        for (final (attributes, share) in [
          (const <CardAttribute>{.wisdom}, 0.8),
          (two, 0.65),
        ]) {
          expect(
            await heightWith(attributes) / alone,
            greaterThan(share),
            reason: '$width, $energy, $attributes',
          );
        }
      }
    }
  });

  testWidgets('has room for labels in the counter step', (tester) async {
    final upgrades = [
      for (final id in ['rally', 'weaken', 'draw'])
        standardUpgrades.firstWhere((one) => one.id == id),
    ];
    for (final width in [56.0, 70.0, 92.0, 150.0]) {
      for (final count in [1, 2, 3]) {
        await _pumpTile(
          tester,
          BoardCardTile(
            definition: upgradedCard(
              fighter(two),
              upgrades.take(count).toList(),
            ),
            words: const GameWords(),
            width: width,
            cue: .counter,
            highlighted: true,
            counter: 2000,
            grantedKeywords: const {.blocker},
          ),
        );
        expect(tester.takeException(), isNull, reason: '$width, $count');
        final tile = tester.getRect(find.byType(BoardCardTile));
        final label = tester.getRect(_key('corsair_granted_keyword_blocker'));
        expect(label.bottom, lessThan(tile.top + tile.height * 0.62));
        // Many on a tiny card get smaller, as elsewhere.
        if (width >= 92 || count == 1 && width >= 70) {
          expect(label.height, greaterThan(5), reason: '$width, $count');
        }
        for (final attribute in two) {
          final sign = _key('corsair_tile_attribute_${attribute.name}');
          expect(tester.getRect(sign).overlaps(label), isFalse);
        }
      }
    }
  });
}
