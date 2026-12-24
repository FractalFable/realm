import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_recipes/tavern_recipes.dart';

import '../sample_recipes.dart';

void main() {
  late FakeRecipeRepository repository;
  late RecipesCubit cubit;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = sampleRepository();
    cubit = RecipesCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
  });
  List<String> ids() => [
    for (final recipe in (cubit.state as RecipesReady).book.recipes) recipe.id,
  ];

  test('loads, fails, and can try again', () async {
    repository.errors.add(offline);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        const RecipesLoading(),
        RecipesFailure(offline),
        const RecipesLoading(),
        RecipesReady(RecipeBook(repository.recipes, sampleMenu)),
      ]),
    );
    await cubit.load();
    await cubit.load();
    await states;
    expect(refusals, 0);
  });

  test('a failed refresh keeps the recipes', () async {
    await cubit.load();
    repository.errors.add(offline);
    expect(await cubit.refresh(), offline);
    expect(ids(), hasLength(3));
  });

  test('only the last of two fetches counts', () async {
    final slow = Completer<void>();
    repository
      ..errors.add(offline)
      ..delay = slow.future;
    final first = cubit.refresh();
    repository.delay = null;
    await cubit.refresh();
    expect(ids(), hasLength(3));
    slow.complete();
    expect(await first, isNull);
    expect(ids(), hasLength(3));
  });

  test('has the change, also when the server refused it', () async {
    await cubit.load();
    await cubit.change((recipes) => recipes.delete('dough'));
    expect(ids(), ['old', 'tomato']);
    repository
      ..recipes = [recipe('other', 'Other')]
      ..errors.add(offline);
    final result = await cubit.change((recipes) => recipes.delete('old'));
    expect(result.errorOrNull, offline);
    expect(ids(), ['other']);
  });

  test('forgets the recipes if they are unknown after a change', () async {
    await cubit.load();
    repository.errors.addAll([null, offline]);
    final result = await cubit.change((recipes) => recipes.delete('old'));
    expect(result.isOk, isTrue);
    expect(cubit.state, RecipesFailure(offline));
  });

  test('keeps the recipes if nothing gets through', () async {
    await cubit.load();
    repository.errors.addAll([offline, offline]);
    await cubit.change((recipes) => recipes.delete('old'));
    expect(ids(), hasLength(3));
  });

  test('says so when the server refuses the person, also late', () async {
    await cubit.load();
    repository.errors.add(forbidden);
    await cubit.refresh();
    expect(refusals, 1);
    final late = Completer<void>();
    repository
      ..errors.add(forbidden)
      ..delay = late.future;
    final change = cubit.change((recipes) => recipes.delete('old'));
    await cubit.close();
    late.complete();
    await change;
    expect(refusals, 2);
    await cubit.load(); // Does nothing any more.
  });

  test('knows what a recipe makes', () {
    final book = RecipeBook(repository.recipes, sampleMenu);
    expect(book.recipes.map((r) => book.itemOf(r)?.id), [null, null, 'soup']);
    expect(book, RecipeBook([...repository.recipes], sampleMenu));
    expect(book, isNot(RecipeBook(const [], sampleMenu)));
    expect(
      book,
      isNot(RecipeBook(repository.recipes, MenuDto(categories: const []))),
    );
  });
}
