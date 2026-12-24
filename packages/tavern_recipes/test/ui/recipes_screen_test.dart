import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_recipes/src/ui/recipes_strings.dart';
import 'package:tavern_recipes/tavern_recipes.dart';

import '../sample_recipes.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_recipes_$name'));

void main() {
  late FakeRecipeRepository repository;
  setUp(() => repository = sampleRepository());

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = RecipesCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(value: cubit, child: const RecipesScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('staff read a recipe', (tester) async {
    await pump(tester);
    expect(find.text('Soup of the day · 4 portions'), findsOneWidget);
    await tap(tester, 'open_tomato');
    for (final text in [
      'Makes: 4 portions',
      'On the menu: Soup of the day',
      'Allergens on the menu: Gluten, Milk',
      '1 kg tomatoes',
      '2.',
      'Boil for 20 minutes.',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await tap(tester, 'close_button');
    await tap(tester, 'open_old');
    expect(
      find.descendant(
        of: _key('read_dialog'),
        matching: find.textContaining('menu'),
      ),
      findsNothing,
    );
    expect(find.text('Steps'), findsNothing);
  });

  testWidgets('finds recipes', (tester) async {
    await pump(tester);
    await tester.enterText(_key('search_field'), 'FLOUR');
    await tester.pumpAndSettle();
    expect(_key('open_dough'), findsOneWidget);
    expect(_key('open_tomato'), findsNothing);
    await tester.enterText(_key('search_field'), 'flour chocolate');
    await tester.pumpAndSettle();
    expect(find.text('No recipe has this.'), findsOneWidget);
    await tap(tester, 'clear_search_button');
    expect(_key('open_tomato'), findsOneWidget);
  });

  testWidgets('says so without recipes', (tester) async {
    repository.recipes = [];
    await pump(tester);
    expect(find.text('There are no recipes yet.'), findsOneWidget);
    expect(_key('search_field'), findsNothing);
  });

  testWidgets('can retry, and speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.errors.add(offline);
    await pump(tester);
    expect(find.textContaining('ni dosegljiv'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('Dnevna juha · 4 portions'), findsOneWidget);
  });

  test('explains every refusal of the server', () {
    ApiError error(ApiErrorCode code) => ApiError(code: code, message: 'No.');
    for (final strings in RecipesStrings.values) {
      expect(strings.explain(error(.conflict)), strings.taken);
      expect(strings.explain(error(.notFound)), strings.gone);
      expect(strings.explain(error(.serviceUnavailable)), strings.unreachable);
      expect(strings.explain(error(.internalError)), strings.failed);
    }
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await tester.enterText(_key('search_field'), 'soup');
      await tester.pumpAndSettle();
      await check(); // Has one more button.
      await tap(tester, 'open_tomato');
      await check();
      semantics.dispose();
    });
  }
}
