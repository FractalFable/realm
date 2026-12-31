import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/catalog_layout_test.dart' show loadRealmFonts;

void main() {
  setUpAll(loadRealmFonts);

  final catalog = buildDefaultCorsairCatalog();
  Finder key(String name) => find.byKey(ValueKey('corsair_statistics_$name'));

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
    int seed = 0xFF1565C0,
    Brightness brightness = .light,
    double textScale = 1,
    CardCatalog? of,
    VoidCallback? onOpenCatalog,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example', primaryColorArgb: seed),
        home: RealmPage(
          child: StatisticsScreen(
            catalog: of ?? catalog,
            onOpenCatalog: onOpenCatalog ?? () {},
            cardActions: (card) => Text('Actions for ${card.id}'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Finder inside(String name, String text) =>
      find.descendant(of: key(name), matching: find.text(text));

  testWidgets('leads from a number to its cards and to one of them', (
    tester,
  ) async {
    await pump(tester);
    expect(inside('cards', '${catalog.byId.length}'), findsOneWidget);
    await tap(tester, 'effect_draw');
    expect(find.byKey(const ValueKey('corsair_statistics_dialog')), findsOne);
    final first = catalog.byId.values.firstWhere(
      (card) => card.abilities.any(
        (ability) => ability.effects.any((e) => e is DrawCardsEffect),
      ),
    );
    expect(find.text(first.nameWithId), findsOneWidget);
    await tap(tester, 'card_${first.id}');
    expect(find.text('Actions for ${first.id}'), findsOneWidget);
  });

  testWidgets('counts only the cards that fit the filters', (tester) async {
    await pump(tester);
    int fits(bool Function(CardDefinition card) test) =>
        catalog.byId.values.where(test).length;
    await tap(tester, 'color');
    await tap(tester, 'color_Blue');
    final blue = fits((card) => card.colors.contains(CardColor.blue));
    expect(inside('cards', '$blue'), findsOneWidget);
    // One color alone cannot be compared.
    expect(key('strength'), findsNothing);
    await tap(tester, 'type');
    await tap(tester, 'type_Event');
    final events = fits(
      (card) => card.colors.contains(CardColor.blue) && card.type == .event,
    );
    expect(inside('cards', '$events'), findsOneWidget);
    await tap(tester, 'clear');
    expect(inside('cards', '${catalog.byId.length}'), findsOneWidget);
    expect(key('clear'), findsNothing);
  });

  testWidgets('says so if no card fits', (tester) async {
    await pump(tester);
    final stages = catalog.byId.values.where(
      (card) => card.setCode == 'EX02' && card.type == .stage,
    );
    final missing = CardColor.values.firstWhere(
      (color) => !stages.any((card) => card.colors.contains(color)),
    );
    await tap(tester, 'set');
    await tap(tester, 'set_EX02');
    await tap(tester, 'type');
    await tap(tester, 'type_Stage');
    expect(key('empty'), findsNothing);
    await tap(tester, 'color');
    await tap(tester, 'color_${cardColorLabel(missing)}');
    expect(key('empty'), findsOneWidget);
    await tap(tester, 'clear');
    expect(key('empty'), findsNothing);
  });

  testWidgets('shows the rest of a long list when asked', (tester) async {
    await pump(tester);
    await tap(tester, 'effect_all');
    expect(inside('effect', 'Show fewer'), findsOneWidget);
    await tap(tester, 'effect_all');
    expect(inside('effect', 'Show fewer'), findsNothing);
  });

  testWidgets('counts again for other cards, and drops the filters', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'color');
    await tap(tester, 'color_Blue');
    final starter = CardCatalog.fromManifest(catalog.packs.first);
    await pump(tester, of: starter);
    expect(inside('cards', '${starter.byId.length}'), findsOneWidget);
    expect(key('clear'), findsNothing);
  });

  testWidgets('leads back to the catalog', (tester) async {
    var isBack = false;
    await pump(tester, onOpenCatalog: () => isBack = true);
    await tap(tester, 'back');
    expect(isBack, isTrue);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(390, 844), 1.0),
    (Size(667, 375), 2.0),
    (Size(1280, 800), 1.0),
  ]) {
    for (final (brightness, seed) in const [
      (Brightness.light, 0xFF1565C0),
      (Brightness.dark, 0xFFB71C1C),
    ]) {
      testWidgets('fits and is accessible: $size, ×$scale, $brightness', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pump(
          tester,
          size: size,
          textScale: scale,
          brightness: brightness,
          seed: seed,
        );
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  }
}
