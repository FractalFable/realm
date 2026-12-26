import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_recipes/src/ui/recipes_strings.dart';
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

  Future<void> pump(
    WidgetTester tester, {
    bool isAdmin = true,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = RecipesCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: RecipesScreen(isAdmin: isAdmin),
          ),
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

  testWidgets('staff read a recipe and cannot change it', (tester) async {
    await pump(tester, isAdmin: false);
    expect(find.text('Soup of the day · 4 portions'), findsOneWidget);
    expect(_key('add_button'), findsNothing);
    expect(_key('menu_tomato'), findsNothing);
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

  testWidgets('adds a recipe, and stays open on an error', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await tap(tester, 'save_button');
    expect(find.text('Enter up to 120 characters.'), findsOneWidget);
    expect(find.textContaining('Enter 1 to 60 lines'), findsOneWidget);
    await tap(tester, 'item_field');
    await tester.tap(find.text('Green salad').last);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: _key('item_field'),
        matching: find.text('Green salad'),
      ),
      findsOneWidget,
    );
    await tester.enterText(_key('makes_field'), ' 2 bowls ');
    await tester.enterText(_key('ingredients_field'), '1 lettuce\n\n oil ');
    await tester.enterText(_key('steps_field'), 'Wash.\nMix.');
    repository.errors.add(
      ApiError(
        code: .conflict,
        message: 'Taken.',
        fieldErrors: const {'name': 'taken'},
      ),
    );
    await tap(tester, 'save_button');
    expect(find.textContaining('already a recipe'), findsOneWidget);
    await tap(tester, 'save_button');
    expect(_key('edit_dialog'), findsNothing);
    expect(
      repository.recipes.last,
      recipe(
        'new-1',
        'Green salad', // From the menu.
        itemId: 'salad',
        makes: '2 bowls',
        ingredients: const ['1 lettuce', 'oil'],
        steps: const ['Wash.', 'Mix.'],
      ),
    );
  });

  testWidgets('takes no typing while it saves', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_dough');
    await tap(tester, 'edit');
    await tester.enterText(_key('name_field'), 'Pasta');
    final answer = Completer<void>();
    repository.delay = answer.future;
    await tester.ensureVisible(_key('save_button'));
    await tester.tap(_key('save_button'));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse);
    for (var presses = 0; presses < 8; presses++) {
      await tester.sendKeyEvent(.tab);
      await tester.pump();
      final focused = primaryFocus!.context!;
      expect(focused.findAncestorWidgetOfExactType<Form>(), isNull);
    }
    answer.complete();
    await tester.pumpAndSettle();
    expect(_key('edit_dialog'), findsNothing);
    expect(repository.recipes.first.name, 'Pasta');
  });

  testWidgets('changes a recipe and keeps the rest of it', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_old');
    await tap(tester, 'edit');
    expect(
      find.text('Something that is no longer on the menu'),
      findsOneWidget,
    );
    await tester.enterText(_key('name_field'), 'Dumplings');
    await tap(tester, 'save_button');
    expect(repository.recipes[1], recipe('old', 'Dumplings', itemId: 'gone'));
    await tap(tester, 'menu_tomato');
    await tap(tester, 'edit');
    await tap(tester, 'item_field');
    await tester.tap(find.text('Nothing on the menu').last);
    await tester.pumpAndSettle();
    await tester.enterText(_key('makes_field'), ' ');
    await tap(tester, 'save_button');
    final changed = repository.recipes.last;
    expect(
      (changed.name, changed.itemId, changed.makes),
      ('Tomato soup', null, null),
    );
    expect(changed.steps, hasLength(2));
  });

  testWidgets('asks before it deletes', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_dough');
    await tap(tester, 'delete');
    await tap(tester, 'cancel_button');
    expect(repository.recipes, hasLength(3));
    await tap(tester, 'menu_dough');
    await tap(tester, 'delete');
    repository.errors.add(offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'menu_dough');
    await tap(tester, 'delete');
    await tap(tester, 'confirm_button');
    expect(_key('open_dough'), findsNothing);
  });

  testWidgets('leaves it to the app when it may not delete', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_dough');
    await tap(tester, 'delete');
    repository.errors.add(forbidden);
    await tap(tester, 'confirm_button');
    expect(find.byKey(const ValueKey('realm_toast')), findsNothing);
    expect(refusals, 1);
  });

  testWidgets('closes the form when no longer an admin', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_dough');
    await tap(tester, 'edit');
    repository.errors.add(forbidden);
    await tap(tester, 'save_button');
    expect(_key('edit_dialog'), findsNothing);
  });

  testWidgets('says what to do without recipes', (tester) async {
    repository.recipes = [];
    await pump(tester);
    expect(find.textContaining('Add the first one'), findsOneWidget);
    expect(_key('search_field'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, isAdmin: false);
    expect(find.text('There are no recipes yet.'), findsOneWidget);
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
      await tap(tester, 'close_button');
      await tap(tester, 'menu_tomato');
      await check();
      await tap(tester, 'edit');
      await tester.enterText(_key('ingredients_field'), '');
      await tap(tester, 'save_button'); // Shows an error.
      await check();
      semantics.dispose();
    });
  }
}
