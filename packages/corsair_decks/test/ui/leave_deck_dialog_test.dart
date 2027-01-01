import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  final catalog = buildStarterCatalog();

  /// The deck builder with a deck that lacks a card and is not saved.
  Future<(DeckBuilderCubit, FakeDeckRepository)> pumpEdited(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    Size size = const Size(390, 719),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final repository = FakeDeckRepository(
      catalog: catalog,
      clock: () => DateTime.utc(2026, 12, 24, 12),
    );
    final cubit = DeckBuilderCubit(repository: repository, catalog: catalog);
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Arena', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: DeckBuilderScreen(catalog: catalog),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    cubit.removeCard('EX01-002');
    await tester.pumpAndSettle();
    return (cubit, repository);
  }

  DeckBuilderReady ready(DeckBuilderCubit cubit) =>
      cubit.state as DeckBuilderReady;

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(_key(key));
    await tester.pumpAndSettle();
  }

  Future<void> pickBlue(WidgetTester tester) async {
    await tap(tester, 'corsair_decks_selector_strip');
    await tester.ensureVisible(_key('corsair_decks_deck_chip_starter-blue'));
    await tester.pumpAndSettle();
    await tap(tester, 'corsair_decks_deck_chip_starter-blue');
  }

  testWidgets('another deck opens once the player has decided', (tester) async {
    final (cubit, _) = await pumpEdited(tester);
    final id = ready(cubit).activeDeckId;

    await pickBlue(tester);
    await tap(tester, 'corsair_decks_leave_cancel');
    expect(ready(cubit).activeDeckId, id);
    expect(ready(cubit).totalMainDeckCards, 49);

    await pickBlue(tester);
    await tap(tester, 'corsair_decks_leave_save');
    expect(ready(cubit).activeDeckId, 'starter-blue');
    final saved = ready(cubit).decks
        .where((deck) => deck.toDeckList().mainDeckCount == 49);
    expect(saved, hasLength(1));

    // Nothing to lose, so nothing to ask.
    cubit.selectDeck(saved.single);
    await tester.pumpAndSettle();
    await pickBlue(tester);
    expect(_key('corsair_decks_leave_dialog'), findsNothing);
    expect(ready(cubit).activeDeckId, 'starter-blue');
  });

  testWidgets('a save that fails says so and loses nothing', (tester) async {
    final (cubit, repository) = await pumpEdited(tester);
    final id = ready(cubit).activeDeckId;
    repository.saveError = ApiError(code: .networkError, message: 'No server');
    await pickBlue(tester);
    await tap(tester, 'corsair_decks_leave_save');
    expect(
      find.descendant(
        of: _key('corsair_decks_leave_dialog'),
        matching: find.text('Save failed: No server'),
      ),
      findsOneWidget,
    );
    await tap(tester, 'corsair_decks_leave_cancel');
    expect(ready(cubit).activeDeckId, id);
    expect(ready(cubit).totalMainDeckCards, 49);
  });

  testWidgets('says why it cannot save while no decks are loaded', (
    tester,
  ) async {
    final (cubit, repository) = await pumpEdited(tester);
    repository.listError = ApiError(code: .networkError, message: 'Gone');
    await cubit.load();
    await tester.pumpAndSettle();
    final leaving = confirmLeavingDeck(
      tester.element(find.byType(DeckBuilderScreen)),
    );
    await tester.pumpAndSettle();
    expect(_key('corsair_decks_leave_not_loaded'), findsOneWidget);
    expect(
      tester.widget<RealmButton>(_key('corsair_decks_leave_save')).onPressed,
      isNull,
    );
    await tap(tester, 'corsair_decks_leave_cancel');
    expect(await leaving, isFalse);
  });

  testWidgets('a new deck asks first', (tester) async {
    final (cubit, _) = await pumpEdited(tester);
    for (final (answer, cards) in [('cancel', 49), ('discard', 50)]) {
      await tap(tester, 'corsair_decks_more_button');
      await tap(tester, 'corsair_decks_new_button');
      await tap(tester, 'corsair_decks_new_color_blue');
      await tap(tester, 'corsair_decks_leave_$answer');
      expect(ready(cubit).totalMainDeckCards, cards);
    }
    expect(ready(cubit).activeDeckId, isNull);
  });

  testWidgets('an empty deck asks first, once its Leader is picked', (
    tester,
  ) async {
    final (cubit, _) = await pumpEdited(tester, size: const Size(1280, 900));
    Future<void> startEmpty() async {
      await tap(tester, 'corsair_decks_more_button');
      await tap(tester, 'corsair_decks_new_button');
      await tap(tester, 'corsair_decks_new_empty');
    }

    await startEmpty();
    await tap(tester, 'corsair_decks_leader_cancel');
    expect(_key('corsair_decks_leave_dialog'), findsNothing);
    expect(ready(cubit).totalMainDeckCards, 49);

    for (final (answer, cards) in [('cancel', 49), ('discard', 0)]) {
      await startEmpty();
      await tap(tester, 'corsair_decks_leader_option_EX01-015');
      await tap(tester, 'corsair_decks_leave_$answer');
      expect(ready(cubit).totalMainDeckCards, cards);
    }
    expect(ready(cubit).leaderId, 'EX01-015');
    expect(ready(cubit).activeDeckId, isNull);
  });

  testWidgets('an import asks first, but only once', (tester) async {
    final (cubit, _) = await pumpEdited(tester, size: const Size(1280, 900));
    final leader = ready(cubit).leaderId;
    Future<void> import(String text) async {
      await tester.enterText(_key('corsair_decks_import_export_field'), text);
      await tap(tester, 'corsair_decks_apply_import_button');
    }

    await tap(tester, 'corsair_decks_more_button');
    await tap(tester, 'corsair_decks_import_export_button');
    final green = buildStarterDeck(.green);
    // The deck as it is replaces nothing, so the next one still asks.
    await tap(tester, 'corsair_decks_apply_import_button');
    expect(_key('corsair_decks_import_issues'), findsOneWidget);
    await import('1x${green.leaderId}');
    await tap(tester, 'corsair_decks_leave_cancel');
    expect(ready(cubit).leaderId, leader);

    await import('1x${green.leaderId}');
    await tap(tester, 'corsair_decks_leave_discard');
    expect(ready(cubit).leaderId, green.leaderId);
    // It was not legal, so the dialog is still there for another try.
    await import(formatDeckListText(green));
    expect(_key('corsair_decks_leave_dialog'), findsNothing);
    expect(_key('corsair_decks_import_export_dialog'), findsNothing);
    expect(ready(cubit).isLegal, isTrue);
  });

  for (final (brightness, seed, size, textScale) in [
    (Brightness.light, 0xFF1565C0, const Size(390, 719), 1.0),
    (Brightness.dark, 0xFFB71C1C, const Size(390, 719), 1.0),
    (Brightness.light, 0xFF1565C0, const Size(320, 443), 2.0),
  ]) {
    testWidgets('is readable in $brightness at $size with text x$textScale', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpEdited(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        textScale: textScale,
      );
      final context = tester.element(find.byType(DeckBuilderScreen));
      unawaited(confirmLeavingDeck(context));
      await tester.pumpAndSettle();
      expect(_key('corsair_decks_leave_dialog'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
