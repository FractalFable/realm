import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

/// The room that the page has on a phone of 390x844 between the bar of the app
/// and its navigation, and on a sideways one of 667x375 beside the rail.
const _phone = Size(390, 719);
const _sideways = Size(578, 316);

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  final catalog = buildDefaultCorsairCatalog();

  Future<DeckBuilderCubit> pumpBuilder(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cubit = DeckBuilderCubit(
      repository: FakeDeckRepository(
        catalog: catalog,
        clock: () => DateTime.utc(2026, 12, 24, 12),
      ),
      catalog: catalog,
    );
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Arena',
          primaryColorArgb: 0xFF1565C0,
        ),
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: DeckBuilderScreen(
              catalog: catalog,
              onPlaySolo: (_) {},
              onSelectForOnline: (_) {},
              onGetHelp: (_, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  for (final (size, textScale) in [
    (_sideways, 1.0),
    (_sideways, 2.0),
    (_phone, 2.0),
    (const Size(320, 443), 1.0),
    (const Size(320, 443), 2.0),
    (const Size(840, 740), 1.0),
    (const Size(840, 740), 1.5),
    (const Size(840, 740), 2.0),
    (const Size(1000, 740), 1.0),
    (const Size(1190, 740), 2.0),
  ]) {
    testWidgets('fits in $size with text x$textScale', (tester) async {
      await pumpBuilder(tester, size: size, textScale: textScale);
      expect(tester.takeException(), isNull);
      if (size.width < deckBuilderExpandedBreakpoint) {
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
        await tester.ensureVisible(_key('corsair_decks_tab_deck'));
        await tester.tap(_key('corsair_decks_tab_deck'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.drag(
        _key('corsair_decks_deck_panel'),
        const Offset(0, -900),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
    });
  }

  testWidgets('shows whole cards of the pool on a phone', (tester) async {
    await pumpBuilder(tester, size: _phone);
    final wholeTiles = find
        .byType(DeckCardTile)
        .evaluate()
        .map((tile) => tester.getRect(find.byWidget(tile.widget)))
        .where((tile) => tile.top >= 0 && tile.bottom <= _phone.height);
    expect(wholeTiles.length, greaterThanOrEqualTo(4));
  });

  testWidgets('scrolls the pool on a sideways phone, also with large text', (
    tester,
  ) async {
    await pumpBuilder(tester, size: _sideways, textScale: 2);
    await tester.ensureVisible(_key('corsair_decks_pool_list'));
    await tester.pumpAndSettle();
    final last = _key('corsair_decks_pool_tile_EX01-014');
    await tester.scrollUntilVisible(
      last,
      300,
      scrollable: find
          .descendant(
            of: _key('corsair_decks_pool_list'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(last, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('says at all times whether the deck is legal and saved', (
    tester,
  ) async {
    await pumpBuilder(tester, size: _phone);
    bool canSave() => _key('corsair_decks_save_button').evaluate().isNotEmpty;
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);
    expect(canSave(), isFalse);

    await tester.tap(_key('corsair_decks_pool_remove_EX01-002'));
    await tester.pumpAndSettle();
    expect(find.text('49/50 · Not saved'), findsOneWidget);
    expect(canSave(), isTrue);

    // The same cards in another order are no change.
    await tester.tap(_key('corsair_decks_pool_add_EX01-002'));
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);

    await tester.tap(_key('corsair_decks_more_button'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_rename_button'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('corsair_decks_name_field'), ' Harbor Watch ');
    await tester.tap(_key('corsair_decks_rename_confirm'));
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Not saved'), findsOneWidget);
    await tester.tap(_key('corsair_decks_save_button'));
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);
    expect(find.text('Harbor Watch'), findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(320, 568), 1.0),
    (Size(667, 375), 2.0),
    (Size(1920, 1080), 1.0),
  ]) {
    testWidgets('searches the decks at $size with text x$scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpBuilder(tester, size: size);
      await tester.tap(_key('corsair_decks_selector_strip'));
      await tester.pumpAndSettle();
      final dialog = _key('corsair_decks_deck_chip_picker');
      final before = tester.getSize(dialog);
      final search = _key('corsair_decks_deck_chip_search');
      await tester.ensureVisible(search);
      await tester.enterText(search, buildStarterDeck(.blue).leaderId);
      await tester.pumpAndSettle();
      expect(tester.getSize(dialog), before);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      expect(_key('corsair_decks_deck_chip_starter-red'), findsNothing);
      final blue = _key('corsair_decks_deck_chip_starter-blue');
      await tester.ensureVisible(blue);
      await tester.pumpAndSettle();
      await tester.tap(blue);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(find.text(buildStarterDeck(.blue).name), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('keeps the changes when the open deck is picked again', (
    tester,
  ) async {
    await pumpBuilder(tester, size: _phone);
    await tester.tap(_key('corsair_decks_pool_remove_EX01-002'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_selector_strip'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('corsair_decks_deck_chip_starter-red'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_deck_chip_starter-red'));
    await tester.pumpAndSettle();
    expect(find.text('49/50 · Not saved'), findsOneWidget);

    await tester.tap(_key('corsair_decks_selector_strip'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_key('corsair_decks_deck_chip_starter-blue'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_deck_chip_starter-blue'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_leave_discard'));
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);
  });

  for (final (width, textScale) in [
    (390.0, 1.0),
    (840.0, 1.0),
    (840.0, 2.0),
    (1190.0, 2.0),
  ]) {
    testWidgets('has Use Online once at $width with text x$textScale', (
      tester,
    ) async {
      await pumpBuilder(tester, size: Size(width, 740), textScale: textScale);
      await tester.tap(_key('corsair_decks_more_button'));
      await tester.pumpAndSettle();
      expect(_key('corsair_decks_select_online_button'), findsOneWidget);
    });
  }

  testWidgets('names the saved deck when it deletes a renamed one', (
    tester,
  ) async {
    final cubit = await pumpBuilder(tester, size: _phone);
    final saved = (cubit.state as DeckBuilderReady).activeSavedDeck!.name;
    cubit.setDeckName('Harbor Watch');
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_more_button'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_delete_button'));
    await tester.pumpAndSettle();
    expect(find.text('"$saved" cannot be brought back.'), findsOneWidget);
    await tester.tap(_key('corsair_decks_delete_confirm'));
    await tester.pumpAndSettle();
    expect((cubit.state as DeckBuilderReady).statusMessage, contains(saved));
  });

  testWidgets('asks before it deletes a deck', (tester) async {
    final cubit = await pumpBuilder(tester, size: _phone);
    DeckBuilderReady state() => cubit.state as DeckBuilderReady;
    final before = state().decks.length;

    Future<void> openQuestion() async {
      await tester.tap(_key('corsair_decks_more_button'));
      await tester.pumpAndSettle();
      await tester.tap(_key('corsair_decks_delete_button'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this deck?'), findsOneWidget);
    }

    await openQuestion();
    await tester.tap(_key('corsair_decks_delete_cancel'));
    await tester.pumpAndSettle();
    expect(state().decks, hasLength(before));

    await openQuestion();
    await tester.tap(_key('corsair_decks_delete_confirm'));
    await tester.pumpAndSettle();
    expect(state().decks, hasLength(before - 1));
    expect(state().activeDeckId, isNot('starter-red'));
  });

  testWidgets('counts the filters, and removes each with a tap', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    // So high that no chip is cut off where the sheet scrolls.
    final cubit = await pumpBuilder(tester, size: const Size(390, 1100));
    DeckBuilderReady state() => cubit.state as DeckBuilderReady;
    expect(find.text('Filters'), findsOneWidget);

    await tester.tap(_key('corsair_decks_filters_button'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_type_character'));
    await tester.ensureVisible(_key('corsair_decks_keyword_evasive'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_keyword_evasive'));
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(_key('corsair_decks_filters_done'));
    await tester.pumpAndSettle();
    expect(find.text('Filters (2)'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await tester.tap(_key('corsair_decks_active_type'));
    await tester.pumpAndSettle();
    expect(find.text('Filters (1)'), findsOneWidget);
    expect(state().typeFilter, isNull);
    expect(state().keywordFilter, CardKeyword.evasive);
    expect(_key('corsair_decks_active_type'), findsNothing);

    await tester.tap(_key('corsair_decks_filters_button'));
    await tester.pumpAndSettle();
    await tester.tap(_key('corsair_decks_filters_clear'));
    await tester.pumpAndSettle();
    expect(state().keywordFilter, isNull);
    semantics.dispose();
  });
}
