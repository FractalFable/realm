import 'dart:io';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'old_menu.dart';
import 'open_venue.dart';

SaveRecipeRequest _recipe(
  String name, {
  String? id,
  String? itemId,
  String? makes,
  List<String> ingredients = const ['1 onion'],
  List<String> steps = const [],
}) => SaveRecipeRequest(
  id: id,
  name: name,
  itemId: itemId,
  makes: makes,
  ingredients: ingredients,
  steps: steps,
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  setUp(() async => venue = await openVenue(postgres));

  Future<List<RecipeDto>> all() async => (await venue.waiter.call(
    getRecipes,
    const EmptyPayload(),
  )).valueOrNull!.recipes;
  Future<ApiResult<void>> save(SaveRecipeRequest recipe) =>
      venue.boss.call(saveRecipe, recipe);
  void expectError(
    ApiResult<Object?> result,
    ApiErrorCode code, [
    Map<String, String> fields = const {},
  ]) {
    expect(result.errorOrNull?.code, code);
    expect(result.errorOrNull!.fieldErrors, fields);
  }

  test('all staff read the recipes that an admin saved, by name', () async {
    expect(await all(), isEmpty);
    await save(
      _recipe(
        ' Štruklji ',
        itemId: 'gone',
        makes: ' 4 portions ',
        ingredients: const ['200 g\tflour', '', ' 2 "eggs", {big} '],
        steps: const ['Knead.', ' ', 'Boil, 10 min.'],
      ),
    );
    await save(_recipe('Tomato soup'));
    await save(_recipe('apple pie'));
    final recipes = await all();
    expect(recipes.map((r) => r.name), [
      'apple pie',
      'Štruklji',
      'Tomato soup',
    ]);
    expect(
      recipes[1],
      RecipeDto(
        id: recipes[1].id,
        name: 'Štruklji',
        itemId: 'gone',
        makes: '4 portions',
        ingredients: const ['200 g flour', '2 "eggs", {big}'],
        steps: const ['Knead.', 'Boil, 10 min.'],
      ),
    );
  });

  test('only admins change recipes, and guests see none', () async {
    await save(_recipe('Soup'));
    final before = await all();
    final changes = <Future<ApiResult<Object?>> Function(Browser)>[
      (who) => who.call(saveRecipe, _recipe('Pie')),
      (who) => who.call(saveRecipe, _recipe('Pie', id: before.single.id)),
      (who) => who.call(deleteRecipe, RecipeIdRequest(before.single.id)),
    ];
    for (final change in changes) {
      expectError(await change(venue.waiter), .forbidden);
      expectError(await change(venue.guest), .unauthorized);
    }
    expectError(
      await venue.guest.call(getRecipes, const EmptyPayload()),
      .unauthorized,
    );
    expect(await all(), before);
  });

  test('changes and deletes a recipe', () async {
    await save(_recipe('Soup', itemId: 'soup', makes: '1 l', steps: ['Boil.']));
    final id = (await all()).single.id;
    expect(
      (await save(_recipe('Stock', id: id, ingredients: ['bones']))).isOk,
      isTrue,
    );
    expect(await all(), [
      RecipeDto(
        id: id,
        name: 'Stock',
        itemId: null,
        makes: null,
        ingredients: const ['bones'],
        steps: const [],
      ),
    ]);
    final request = RecipeIdRequest(id);
    expect((await venue.boss.call(deleteRecipe, request)).isOk, isTrue);
    expectError(await venue.boss.call(deleteRecipe, request), .notFound);
    expectError(await save(_recipe('Stock', id: id)), .notFound);
    expect(await all(), isEmpty);
  });

  test('two recipes never have the same name', () async {
    const taken = {'name': 'taken'};
    await save(_recipe('Soup'));
    await save(_recipe('Pie'));
    expectError(await save(_recipe(' Soup')), .conflict, taken);
    final pie = (await all()).first;
    expectError(await save(_recipe('Soup', id: pie.id)), .conflict, taken);
    expect((await save(_recipe('Pie', id: pie.id))).isOk, isTrue);
    expect(await all(), hasLength(2));
  });

  test('takes the longest recipe, in any script', () async {
    final longest = _recipe(
      '料' * 120,
      makes: '料' * 60,
      ingredients: List.filled(60, '🍅' * 120),
      steps: List.filled(40, '🍅' * 500),
    );
    expect((await save(longest)).isOk, isTrue);
    expect((await all()).single.steps, longest.steps);
  });

  test('refuses bad input', () async {
    for (final (field, bad) in [
      ('name', _recipe(' ')),
      ('itemId', _recipe('Soup', itemId: ' ')),
      ('itemId', _recipe('Soup', itemId: 'a\u0000')),
      ('makes', _recipe('Soup', makes: '')),
      ('ingredients', _recipe('Soup', ingredients: const [' '])),
      ('steps', _recipe('Soup', steps: ['x' * 501])),
    ]) {
      expectError(await save(bad), .validationFailed, {field: 'invalid'});
    }
    for (final id in ['x', '\u0000', '00000000-0000-0000-0000-000000000000']) {
      expectError(await save(_recipe('Soup', id: id)), .notFound);
      expectError(
        await venue.boss.call(deleteRecipe, RecipeIdRequest(id)),
        .notFound,
      );
    }
    expect(await all(), isEmpty);
  });

  test('importing the menu again keeps what a recipe makes', () async {
    final menu = await venue.database.menu.load();
    final item = menu.categories.first.items.first;
    await save(_recipe('Soup', itemId: item.id));
    await venue.database.menu.replace(menu);
    expect((await all()).single.itemId, item.id);
  });

  test('adding recipes keeps what was in the database', () async {
    final url = postgres.url(await postgres.createDatabase());
    final old = Directory.systemTemp.createTempSync('migrations_');
    addTearDown(() => old.deleteSync(recursive: true));
    final files = Directory('migrations').listSync().whereType<File>();
    final added = files
        .map((file) => file.uri.pathSegments.last)
        .singleWhere((name) => name.endsWith('_recipes.sql'));
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      if (name.compareTo(added) < 0) {
        file.copySync('${old.path}/$name');
      }
    }
    Future<TavernDatabase> open(Directory migrations) async =>
        (await TavernDatabase.open(
          {'DATABASE_URL': url},
          defaultMigrations: migrations,
          defaultAuthMigrations: Directory(
            '../../packages/realm_auth/migrations',
          ),
        ))!;
    final before = await open(old);
    final menu = await insertOldMenu(url);
    await before.close();

    final after = await open(Directory('migrations'));
    addTearDown(after.close);
    expect(await after.menu.load(), menu);
    expect((await after.recipes.load()).recipes, isEmpty);
  });

  test('the database refuses bad rows', () async {
    final pool = openDatabase(venue.databaseUrl);
    addTearDown(pool.close);
    Future<Object?> add(String values) => pool.execute(
      'INSERT INTO recipes (name, item_id, makes, ingredients, steps) '
      'VALUES ($values)',
    );
    await add("'Soup', NULL, NULL, '{onion}', '{}'");
    for (final values in [
      "' ', NULL, NULL, '{onion}', '{}'",
      "'Pie', ' ', NULL, '{onion}', '{}'",
      "'Pie', NULL, ' ', '{onion}', '{}'",
      "'Pie', NULL, NULL, '{}', '{}'",
      "'Pie', NULL, NULL, '{NULL}', '{}'",
      "'Pie', NULL, NULL, '{onion}', '{NULL}'",
      "'Pie', NULL, NULL, '{onion}', array_fill('x'::text, ARRAY[41])",
    ]) {
      await expectLater(add(values), throwsA(anything), reason: values);
    }
  });
}
