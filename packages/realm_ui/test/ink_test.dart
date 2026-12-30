import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  setUpAll(loadRealmFonts);

  // Strong, pale, dark, gray, and the ends of the scale.
  const brands = [
    ...[0xFFE8261C, 0xFF1D6FE8, 0xFF0FA3A3, 0xFF1FA34A, 0xFFFFC21A],
    ...[0xFFC4123A, 0xFFF0288C, 0xFF7B3FF2, 0xFF8494A3, 0xFF3A46C8],
    ...[0xFFFFFFFF, 0xFF000000, 0xFFFFFF00, 0xFF14060A],
  ];

  for (final brightness in Brightness.values) {
    test('text can be read in ink of every color, $brightness', () {
      for (final brand in brands) {
        final colors = RealmColors.of(Color(brand), brightness, finish: .ink);
        final grounds = {
          'ground': colors.ground,
          'surface': colors.surface,
          'raised': colors.raised,
          'sunken': colors.sunken,
          'shard': colors.shard,
        };
        final texts = {
          'ink': colors.ink,
          'inkSoft': colors.inkSoft,
          'brand': colors.brand,
          'leaf': colors.leaf,
          'ember': colors.ember,
          'danger': colors.danger,
          'rare': colors.rare,
        };
        final name = brand.toRadixString(16);
        for (final MapEntry(key: ground, value: below) in grounds.entries) {
          for (final MapEntry(key: text, value: color) in texts.entries) {
            expect(
              _contrast(color, below),
              greaterThanOrEqualTo(4.5),
              reason: '$text on $ground with $name',
            );
          }
        }
        for (final (text, below) in [
          (colors.onSplash, colors.splash),
          (colors.onBrand, colors.brand),
          (colors.onDanger, colors.danger),
          (colors.onBrandSoft, colors.brandSoft),
          (colors.onNight, colors.night),
        ]) {
          expect(_contrast(text, below), greaterThanOrEqualTo(4.5));
        }
        expect(_contrast(colors.splash, colors.surface), greaterThan(2.99));
      }
    });

    test('a page of ink takes a hint of its color, $brightness', () {
      final red = RealmColors.of(
        const Color(0xFFE8261C),
        brightness,
        finish: .ink,
      );
      final blue = RealmColors.of(
        const Color(0xFF1D6FE8),
        brightness,
        finish: .ink,
      );
      expect(red.surface.r, greaterThan(red.surface.b));
      expect(blue.surface.b, greaterThan(blue.surface.r));
      if (brightness == .dark) {
        // Whatever the color is, an OLED screen is off there.
        expect([
          red.ground,
          blue.ground,
        ], everyElement(const Color(0xFF000000)));
      }
    });
  }

  test('without a finish, an app looks as it always did', () {
    final branding = AppBranding(name: 'Example', primaryColorArgb: 0xFF6B2D5C);
    final style = RealmStyle(branding);
    expect(style.isInk, isFalse);
    expect(style.colors.splash, style.colors.brand);
    expect(style.colors.shard, style.colors.ground);
    expect(
      style.plate(.card, color: style.colors.surface),
      BoxDecoration(color: style.colors.surface, borderRadius: Leaf.card),
    );
    expect(style, isNot(RealmStyle(branding, finish: .ink)));
  });

  testWidgets('a finger can touch all of each control of ink', (tester) async {
    await tester.pumpWidget(
      RealmApp(
        title: 'Example',
        finish: .ink,
        home: RealmPage(
          child: ListView(
            children: [
              const InkTitle(child: Text('Title')),
              RealmCard(
                key: const ValueKey('card'),
                onPressed: () {},
                child: const Text('Card'),
              ),
              RealmButton(
                key: const ValueKey('button'),
                onPressed: () {},
                child: const Text('Button'),
              ),
              RealmChip(
                key: const ValueKey('chip'),
                selected: true,
                onSelected: (_) {},
                child: const Text('Chip'),
              ),
              RealmSwitchTile(
                title: const Text('Switch'),
                value: true,
                onChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
  });

  testWidgets('ink can be drawn where there is no room yet', (tester) async {
    await tester.pumpWidget(
      const RealmApp(
        title: 'Example',
        finish: .ink,
        home: Center(
          child: SizedBox.shrink(child: RealmPage(child: SizedBox())),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('only ink can be touched beside its edges', (tester) async {
    for (final finish in RealmFinish.values) {
      var taps = 0;
      await tester.pumpWidget(
        RealmApp(
          key: ValueKey(finish),
          title: 'Example',
          finish: finish,
          home: Center(
            child: SizedBox.square(
              dimension: 100,
              child: RealmCard(
                onPressed: () => taps++,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final card = tester.getRect(find.byType(RealmCard));
      await tester.tapAt(card.topLeft + const Offset(1, 1));
      expect(taps, finish == .ink ? 1 : 0);
    }
  });

  testWidgets('a page in a page has no shards of its own', (tester) async {
    await tester.pumpWidget(
      const RealmApp(
        title: 'Example',
        finish: .ink,
        home: RealmPage(child: RealmPage(child: SizedBox())),
      ),
    );
    final grounds = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .where((paint) => paint.painter is InkGroundPainter);
    expect(grounds, hasLength(1));
  });
}
