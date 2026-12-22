import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest/src/app.dart';
import 'package:tavern_menu/tavern_menu.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_venue/tavern_venue.dart';

final _menu = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'drinks',
      name: LocalizedText(const {'en': 'Drinks', 'sl': 'Pijače'}),
      items: [
        MenuItemDto(
          id: 'lemonade',
          name: LocalizedText(const {'en': 'Lemonade', 'sl': 'Limonada'}),
          price: Money(minorUnits: 290, currencyCode: 'EUR'),
        ),
      ],
    ),
  ],
);

void main() {
  Future<void> pump(
    WidgetTester tester, {
    String name = 'Example Venue',
    int color = 0xFF6B2D5C,
    ThemeMode themeMode = .light,
  }) async {
    await tester.pumpWidget(
      TavernGuestApp(
        key: UniqueKey(),
        venueRepository: FakeVenueRepository(
          openingHours: [
            Future.value(
              Ok(
                OpeningHoursDto(
                  weekly: {
                    for (final day in Weekday.values)
                      day: [
                        OpeningPeriod.parse(opens: '10:00', closes: '22:00'),
                      ],
                  },
                ),
              ),
            ),
          ],
        ),
        menuRepository: FakeMenuRepository([Future.value(Ok(_menu))]),
        bootstrap: VenueBootstrap(
          branding: VenueBranding(name: name, primaryColorArgb: color),
        ),
        themeMode: themeMode,
      ),
    );
    await tester.pumpAndSettle();
  }

  ColorScheme scheme(WidgetTester tester) => Theme.of(
    tester.element(find.byKey(const ValueKey('tavern_guest_scaffold'))),
  ).colorScheme;

  testWidgets("uses the venue's name and color, light and dark", (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Example Venue'), findsOneWidget);
    final light = scheme(tester);
    expect(light.brightness, Brightness.light);

    await pump(
      tester,
      name: 'Second Venue',
      color: 0xFF1B5E20,
      themeMode: .dark,
    );
    expect(find.text('Second Venue'), findsOneWidget);
    expect(scheme(tester).brightness, Brightness.dark);
    expect(scheme(tester).primary, isNot(light.primary));
  });

  testWidgets('shows the menu and switches language', (tester) async {
    await pump(tester);
    expect(find.text('Lemonade'), findsOneWidget);
    expect(find.text('Open today 10:00–22:00'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('tavern_guest_language_button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Limonada'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Danes odprto 10:00–22:00'), findsOneWidget);
  });

  testWidgets("starts in the browser's language", (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Limonada'), findsOneWidget);
  });

  testWidgets('meets accessibility guidelines on phone and desktop', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      await tester.binding.setSurfaceSize(size);
      await pump(tester);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }
    semantics.dispose();
  });
}
