import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/table_zones.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

Finder _key(String name) => find.byKey(ValueKey('corsair_tile_$name'));

void main() {
  final card = CardDefinition(
    id: 'TEST-001',
    name: 'Example Scout',
    type: .character,
    colors: const {.blue},
    cost: 4,
    power: 5000,
    counter: 1000,
  );

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    PlayerLook look = const PlayerLook(),
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    ImageProvider? picture,
  }) async {
    final looks = PlayerLooks(MemoryAppStorage())..look = look;
    addTearDown(looks.dispose);
    await tester.pumpWidget(
      LookScope(
        looks: looks,
        child: EnergyPictureScope(
          picture: picture,
          child: RealmApp(
            title: 'Example Realm',
            branding: AppBranding(name: 'Example', primaryColorArgb: seed),
            brightness: brightness,
            home: RealmPage(child: Center(child: child)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  BoardCardTile tile(
    CardSign sign, {
    double width = 114,
    int counter = 2000,
    int? place,
    bool isMarked = false,
  }) => BoardCardTile(
    definition: card,
    words: const GameWords(),
    width: width,
    counter: counter,
    cue: switch (sign) {
      .energy => .charge,
      .counter => .counter,
      .target => .target,
      .block => .block,
      .chosen => null,
    },
    highlighted: true,
    selected: sign == .chosen,
    place: place,
    effectiveCost: isMarked ? 9 : null,
    effectivePower: isMarked ? 12000 : null,
    grantedKeywords: isMarked ? const {.rush, .banish} : const {},
  );

  for (final (brightness, seed) in const [
    (Brightness.light, 0xFF6B2D5C),
    (Brightness.dark, 0xFF0B6E4F),
  ]) {
    testWidgets('every design is on the card that it is for, at every size, '
        '${brightness.name}', (tester) async {
      for (final style in SignStyle.values) {
        for (final width in [48.0, 114.0, 194.0]) {
          await show(
            tester,
            tile(style.sign, width: width, isMarked: true),
            look: const PlayerLook(showsBlockSign: true).withSign(style),
            brightness: brightness,
            seed: seed,
          );
          expect(tester.takeException(), isNull);
          final isCounter = style.sign == .counter;
          final sign = _key(isCounter ? 'counter_mark' : 'cue');
          expect(sign, findsOneWidget, reason: style.name);
          expect(_key(isCounter ? 'cue' : 'counter_mark'), findsNothing);
          if (style == .edge) {
            expect(tester.widget(sign), isA<CounterMark>());
          } else {
            expect(tester.widget<SignArt>(sign).style, style);
          }
          // The numbers in the corners stay free.
          final place = tester.getRect(sign);
          for (final pill in [
            _key('cost_pill'),
            _key('power_pill'),
            if (isCounter)
              for (final keyword in ['rush', 'banish'])
                find.byKey(ValueKey('corsair_granted_keyword_$keyword')),
          ]) {
            expect(
              tester.getRect(pill).deflate(1).overlaps(place),
              isFalse,
              reason: '$pill below ${style.name} at $width',
            );
          }
        }
      }
    });
  }

  testWidgets('a round Counter says what it adds once, if it adds something', (
    tester,
  ) async {
    for (final style in CardSign.counter.styles.where((s) => s != .edge)) {
      final look = const PlayerLook().withSign(style);
      await show(tester, tile(.counter), look: look);
      final numbers = find.descendant(
        of: _key('counter_mark'),
        matching: find.text('+2000'),
      );
      expect(numbers, findsNWidgets(2)); // The line around it, and itself.
      expect(find.text('+2000'), findsNWidgets(2));
      expect(_key('changed_counter_pill'), findsNothing);
      final mark = tester.getRect(_key('counter_mark'));
      final whole = tester.getRect(find.byType(BoardCardTile));
      // The printed text begins below it.
      expect(mark.bottom, lessThanOrEqualTo(whole.top + whole.height * 0.61));
      expect(mark.right, lessThan(whole.center.dx + 1));

      await show(tester, tile(.counter, counter: 0), look: look);
      expect(_key('counter_mark'), findsOneWidget);
      expect(find.textContaining('+'), findsNothing);
    }
  });

  testWidgets('labels are in every design, and never make a number smaller', (
    tester,
  ) async {
    for (final labels in LabelStyle.values) {
      for (final width in [48.0, 114.0, 194.0]) {
        Future<Rect> powerWith(Set<CardKeyword> granted) async {
          await show(
            tester,
            BoardCardTile(
              definition: card,
              words: const GameWords(),
              width: width,
              inPlay: true,
              effectivePower: 12000,
              effectiveCost: 9,
              grantedKeywords: granted,
              instance: CardInstance(
                instanceId: 'a',
                cardId: card.id,
                attachedEnergy: granted.length,
              ),
            ),
            look: PlayerLook(labels: labels),
          );
          expect(tester.takeException(), isNull);
          return tester.getRect(_key('power_pill'));
        }

        final power = await powerWith(const {});
        final tile = tester.getRect(find.byType(BoardCardTile));
        for (final keyword in CardKeyword.values) {
          expect(await powerWith({keyword}), power);
          final label = tester.getRect(
            find.byKey(ValueKey('corsair_granted_keyword_${keyword.name}')),
          );
          expect(tile.contains(label.centerLeft), isTrue);
          expect(tile.contains(label.centerRight), isTrue);
          expect(
            find.byType(CardLabel),
            labels == .plain ? findsNothing : findsNWidgets(2),
          );
        }
      }
    }
  });

  testWidgets('a chosen card says its place in every design', (tester) async {
    for (final style in CardSign.chosen.styles) {
      await show(
        tester,
        tile(.chosen, place: 12),
        look: const PlayerLook().withSign(style),
      );
      expect(
        find.descendant(of: _key('cue'), matching: find.text('12')),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the small shield and a token follow the choice', (tester) async {
    final blocker = BoardCardTile(
      definition: card,
      words: const GameWords(),
      width: 114,
      isBlocker: true,
    );
    // Its label says it already, so there is none until the player wants it.
    await show(tester, blocker);
    expect(_key('shield'), findsNothing);
    const look = PlayerLook(showsBlockSign: true);
    await show(tester, blocker, look: look);
    expect(
      tester.widget<SignArt>(_key('shield')).style,
      SignStyle.stickerBlock,
    );
    await show(tester, blocker, look: look.withSign(.shield));
    expect(tester.widget(_key('shield')), isNot(isA<SignArt>()));
    await show(tester, blocker, look: look.withSign(.crest));
    expect(tester.widget<SignArt>(_key('shield')).style, SignStyle.crest);

    await show(tester, const EnergyToken(active: true, size: 40));
    expect(find.byType(SignArt), findsOneWidget);
    await show(tester, const EnergyToken(active: false, size: 40));
    expect(find.byType(SignArt), findsNothing);
  });

  testWidgets('the picture of Energy shows, or the letters without one', (
    tester,
  ) async {
    const sign = SignArt(style: .picture, size: 60);
    bool drawsLetters() => tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(SignArt),
            matching: find.byType(CustomPaint),
          ),
        )
        .any(
          (paint) => switch (paint.painter) {
            SignPainter(:final style) => style == .print,
            _ => false,
          },
        );
    await show(tester, sign);
    expect(drawsLetters(), isTrue);

    final picture = MemoryImage(_png);
    await show(tester, sign, picture: picture);
    expect(drawsLetters(), isTrue); // Until it is loaded.
    await tester.runAsync(
      () => precacheImage(picture, tester.element(find.byType(SignArt))),
    );
    await tester.pumpAndSettle();
    expect(drawsLetters(), isFalse);

    final damaged = MemoryImage(utf8.encode('no picture'));
    await show(tester, sign, picture: damaged);
    await tester.runAsync(
      () => precacheImage(
        damaged,
        tester.element(find.byType(SignArt)),
        onError: (_, _) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(drawsLetters(), isTrue);
    expect(tester.takeException(), isNull);
  });
}
