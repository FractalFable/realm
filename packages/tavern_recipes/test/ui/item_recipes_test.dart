import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_recipes/tavern_recipes.dart';

import '../sample_recipes.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_recipes_$name'));

void main() {
  late FakeRecipeRepository repository;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = sampleRepository();
  });

  Future<void> open(
    WidgetTester tester, {
    String itemId = 'soup',
    String itemName = 'Soup of the day',
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
    bool settles = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                readRecipesFor(
                  context,
                  itemId: itemId,
                  itemName: itemName,
                  repository: repository,
                  onRefused: () => refusals++,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    // The spinner never settles.
    settles
        ? await tester.pumpAndSettle()
        : await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('shows how to make the item, with its allergens', (tester) async {
    await open(tester);
    for (final text in [
      'Soup of the day',
      'Tomato soup',
      'Makes: 4 portions',
      'Allergens on the menu: Gluten, Milk',
      '1 kg tomatoes',
      'Boil for 20 minutes.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Dough'), findsNothing);
    await tester.tap(_key('close_button'));
    await tester.pumpAndSettle();
    expect(_key('item_dialog'), findsNothing);
  });

  testWidgets('shows every recipe of the item', (tester) async {
    repository.recipes = [
      recipe('a', 'Croutons', itemId: 'soup', ingredients: const ['Bread']),
      recipe('b', 'Soup of the day', itemId: 'soup'),
    ];
    await open(tester);
    expect(find.text('Croutons'), findsOneWidget);
    expect(find.text('Bread'), findsOneWidget);
    // The title, and the name of the second recipe.
    expect(find.text('Soup of the day'), findsNWidgets(2));
    await tester.tap(_key('close_button'));
    await tester.pumpAndSettle();
    // Alone, and called like the item, it needs no name of its own.
    repository.recipes = [repository.recipes.last];
    await open(tester);
    expect(find.text('Soup of the day'), findsOneWidget);
  });

  testWidgets('shows a recipe for an item that is gone from the menu', (
    tester,
  ) async {
    await open(tester, itemId: 'gone', itemName: 'Štruklji');
    expect(find.text('1 onion'), findsOneWidget);
    expect(find.textContaining('Allergens'), findsNothing);
  });

  testWidgets('says that somebody deleted it meanwhile', (tester) async {
    await open(tester, itemId: 'salad', itemName: 'Green salad');
    expect(find.text('There is no recipe for this any more.'), findsOneWidget);
  });

  testWidgets('tries again after it could not load', (tester) async {
    repository.errors.add(offline);
    await open(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tester.tap(_key('retry_button'));
    await tester.pumpAndSettle();
    expect(find.text('Tomato soup'), findsOneWidget);
    expect(_key('retry_button'), findsNothing);
    expect(refusals, 0);
  });

  testWidgets('reports a refusal, also after it was closed', (tester) async {
    final gate = Completer<void>();
    repository
      ..delay = gate.future
      ..errors.add(ApiError(code: .unauthorized, message: 'Who?'));
    await open(tester, settles: false);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(_key('close_button'));
    await tester.pumpAndSettle();
    expect(refusals, 0);
    gate.complete();
    await tester.pumpAndSettle();
    expect(refusals, 1);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFFFFC107, Size(390, 844)),
    (Brightness.dark, 0xFF6B2D5C, Size(1280, 800)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, brightness: brightness, seed: seed, size: size);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
