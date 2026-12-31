import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final catalog = buildStarterCatalog();
  final fixedTime = DateTime.utc(2026, 12, 24, 12);

  Future<DeckBuilderCubit> pumpBuilder(
    WidgetTester tester, {
    FakeDeckRepository? repository,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    Size size = const Size(1280, 800),
    DeckArtBuilder? art,
    void Function(DeckList deck)? onPlaySolo,
    void Function(SavedDeckDto deck)? onSelectForOnline,
    void Function(DeckList deck, GameFormat? format)? onGetHelp,
    void Function(String? leaderId, GameFormat? format)? onBuild,
    Future<DeckList?> Function(BuildContext context)? onReadPicture,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo =
        repository ??
        FakeDeckRepository(catalog: catalog, clock: () => fixedTime);
    final cubit = DeckBuilderCubit(repository: repo, catalog: catalog);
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
            child: DeckBuilderScreen(
              catalog: catalog,
              art: art,
              onPlaySolo: onPlaySolo,
              onSelectForOnline: onSelectForOnline,
              onGetHelp: onGetHelp,
              onBuild: onBuild,
              onReadPicture: onReadPicture,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  testWidgets('renders expanded 2-pane layout on wide screens', (tester) async {
    await pumpBuilder(tester);
    expect(
      find.byKey(const ValueKey('corsair_decks_expanded_layout')),
      findsOneWidget,
    );
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('corsair_decks_cost_curve')),
      findsOneWidget,
    );
    expect(find.text('Crimson Lookout'), findsWidgets);
  });

  testWidgets('asks for help with the deck as it is now', (tester) async {
    DeckList? asked;
    void help(DeckList deck, GameFormat? _) => asked = deck;

    final cubit = await pumpBuilder(
      tester,
      size: const Size(1920, 1080),
      onGetHelp: help,
    );
    final deck = cubit.state as DeckBuilderReady;
    final removed = deck.toDeckList().mainDeck.first.cardId;
    cubit.removeCard(removed);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_decks_helper_button')));
    expect(asked?.mainDeckCount, 49);

    asked = null;
    await pumpBuilder(tester, size: const Size(390, 844), onGetHelp: help);
    expect(
      find.byKey(const ValueKey('corsair_decks_helper_button')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('corsair_decks_more_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deck Helper'));
    await tester.pumpAndSettle();
    expect(asked?.mainDeckCount, 50);
  });

  testWidgets(
    'opens the deck from a picture, and asks before it replaces one',
    (tester) async {
      DeckList? inPicture;
      final cubit = await pumpBuilder(
        tester,
        onReadPicture: (_) async => inPicture,
      );
      DeckBuilderReady state() => cubit.state as DeckBuilderReady;
      Future<void> tap(String name) async {
        final target = find.byKey(ValueKey(name));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> read(DeckList? deck) async {
        inPicture = deck;
        await tap('corsair_decks_more_button');
        await tap('corsair_decks_new_button');
        await tap('corsair_decks_new_picture');
      }

      final before = state().toDeckList();
      await read(null);
      expect(state().hasSameCards(before.leaderId, before.mainDeck), isTrue);
      expect(state().activeDeckId, isNotNull);

      // It need not be legal.
      final entries = before.mainDeck.take(2).toList();
      await read(
        DeckList(name: 'Copied', leaderId: before.leaderId, mainDeck: entries),
      );
      expect(state().activeDeckId, isNull);
      expect(state().draftName, 'Copied');
      expect(state().entries, entries);

      await read(before);
      expect(state().draftName, 'Copied', reason: 'it is not saved yet');
      await tap('corsair_decks_leave_discard');
      expect(state().draftName, before.name);
    },
  );

  testWidgets('lets the bot build a deck, and leaves the open one alone', (
    tester,
  ) async {
    final asked = <String?>[];
    final cubit = await pumpBuilder(
      tester,
      onBuild: (leaderId, _) => asked.add(leaderId),
    );
    final before = cubit.state;
    Future<void> tap(String name) async {
      final target = find.byKey(ValueKey(name));
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> choose(String who) async {
      await tap('corsair_decks_more_button');
      await tap('corsair_decks_new_button');
      await tap('corsair_decks_new_bot_$who');
    }

    await choose('random');
    expect(asked, [null]);
    await choose('leader');
    await tap('corsair_decks_leader_cancel');
    expect(asked, [null]);
    await choose('leader');
    await tap('corsair_decks_leader_option_EX01-001');
    expect(asked, [null, 'EX01-001']);
    expect(cubit.state, same(before));
  });

  testWidgets('says whether the chosen deck is legal', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBuilder(tester);
    expect(
      find.bySemanticsLabel(RegExp('50/50 Legal · Saved')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_selector_strip')),
    );
    await tester.pumpAndSettle();
    final chosen = find.byWidgetPredicate(
      (widget) => widget is RealmPressable && (widget.selected ?? false),
    );
    final deck = find.descendant(
      of: chosen,
      matching: find.bySemanticsLabel(RegExp('Legal')),
    );
    expect(deck, findsWidgets);
    semantics.dispose();
  });

  testWidgets('renders compact tabbed layout on narrow screens', (
    tester,
  ) async {
    await pumpBuilder(tester, size: const Size(390, 844));
    expect(
      find.byKey(const ValueKey('corsair_decks_compact_layout')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('corsair_decks_tab_cards')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('corsair_decks_tab_deck')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('corsair_decks_tab_deck')));
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('corsair_decks_cost_curve')),
      findsOneWidget,
    );
  });

  testWidgets('updates legality live and invokes Play Solo & Use Online', (
    tester,
  ) async {
    DeckList? soloDeck;
    SavedDeckDto? onlineDeck;
    await pumpBuilder(
      tester,
      onPlaySolo: (deck) => soloDeck = deck,
      onSelectForOnline: (deck) => onlineDeck = deck,
    );

    // Legal initially: tapping Play Solo and Use Online both succeed.
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_play_solo_button')),
    );
    expect(soloDeck?.leaderId, 'EX01-001');
    expect(soloDeck?.mainDeckCount, 50);

    await tester.tap(find.byKey(const ValueKey('corsair_decks_more_button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_select_online_button')),
    );
    await tester.pumpAndSettle();
    expect(onlineDeck?.id, 'starter-red');

    // Removing one copy makes deck 49/50 illegal and disables Play Solo.
    soloDeck = null;
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_pool_remove_EX01-002')),
    );
    await tester.pumpAndSettle();
    expect(find.text('49/50 · Not saved'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_play_solo_button')),
    );
    expect(soloDeck, isNull);

    // Adding the copy back restores legality.
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_pool_add_EX01-002')),
    );
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('a wrong number of cards is red and moves nothing in '
        '${brightness.name}', (tester) async {
      final cubit = await pumpBuilder(tester, brightness: brightness);
      final size = find.byKey(const ValueKey('corsair_decks_deck_size'));
      final row = find.byKey(const ValueKey('corsair_decks_deck_row_EX01-002'));
      Color? color() => tester.widget<Text>(size).style?.color;
      String? text() => tester.widget<Text>(size).data;
      final danger = RealmStyle.of(tester.element(size)).colors.danger;
      final panel = find.byKey(const ValueKey('corsair_decks_deck_panel'));
      Offset place() => tester.getTopLeft(row) - tester.getTopLeft(panel);
      final before = place();
      expect(text(), '50/50');
      expect(color(), isNot(danger));

      cubit.removeCard('EX01-002');
      await tester.pumpAndSettle();
      expect(text(), '49/50');
      expect(color(), danger);
      expect(
        find.byKey(const ValueKey('corsair_decks_legality_banner')),
        findsNothing,
      );
      expect(place(), before);

      cubit.addCard('EX01-002');
      final other = (cubit.state as DeckBuilderReady).entries.firstWhere(
        (entry) => entry.count < 4,
      );
      cubit.addCard(other.cardId);
      await tester.pumpAndSettle();
      expect(text(), '51/50');
      expect(color(), danger);
    });
  }

  testWidgets('counts the cards with each counter', (tester) async {
    final cubit = await pumpBuilder(tester);
    void expectCounts() {
      final counts = {0: 0, 1000: 0, 2000: 0};
      for (final entry in (cubit.state as DeckBuilderReady).entries) {
        final counter = catalog[entry.cardId]!.counter;
        counts[counter] = (counts[counter] ?? 0) + entry.count;
      }
      for (final MapEntry(key: counter, value: count) in counts.entries) {
        final tile = find.byKey(ValueKey('corsair_decks_counter_$counter'));
        expect(
          find.descendant(of: tile, matching: find.text('$count')),
          findsOneWidget,
        );
      }
    }

    expectCounts();
    cubit.removeCard('EX01-002');
    await tester.pumpAndSettle();
    expectCounts();
  });

  testWidgets('no card moves while copies are added', (tester) async {
    final cubit = await pumpBuilder(tester);
    Finder key(String name) => find.byKey(ValueKey('corsair_decks_$name'));
    int count() => (cubit.state as DeckBuilderReady).countOf('EX01-002');
    final card = key('pool_card_EX01-002');
    // The letters of tests are so wide that the line about a deck with issues
    // is two lines high, so it has some all the time.
    final other = (cubit.state as DeckBuilderReady).entries.firstWhere(
      (entry) => entry.cardId != 'EX01-002',
    );
    cubit.removeCard(other.cardId);
    await tester.pumpAndSettle();
    final before = tester.getRect(card);

    // One too many: the reason is above the page, not in it.
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(count(), 4);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('realm_toast')),
        matching: find.textContaining('Max 4 copies of'),
      ),
      findsOneWidget,
    );
    expect(tester.getRect(card), before);

    // It goes away by itself, and comes back with the next click.
    final toast = find.byKey(const ValueKey('realm_toast'));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(toast, findsNothing);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(toast, findsOneWidget);

    // The next change takes it away.
    await tester.tap(key('pool_remove_EX01-002'));
    await tester.pumpAndSettle();
    expect(toast, findsNothing);
    expect(tester.getRect(card), before);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(count(), 4);
    expect(tester.getRect(card), before);
  });

  testWidgets('a right click fills up to four copies, in both lists', (
    tester,
  ) async {
    final cubit = await pumpBuilder(tester);
    int count() => (cubit.state as DeckBuilderReady).countOf('EX01-002');
    for (final list in ['pool', 'deck']) {
      cubit
        ..removeCard('EX01-002')
        ..removeCard('EX01-002')
        ..removeCard('EX01-002');
      await tester.pumpAndSettle();
      expect(count(), 1);
      await tester.tap(
        find.byKey(ValueKey('corsair_decks_${list}_card_EX01-002')),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(count(), 4, reason: list);
      expect(find.byKey(const ValueKey('realm_toast')), findsNothing);
    }
  });

  testWidgets('shows the pictures of all cards, and the statistics on demand', (
    tester,
  ) async {
    final asked = <String>{};
    final cubit = await pumpBuilder(
      tester,
      art: (_, card, _, _) {
        asked.add(card.id);
        return const SizedBox.expand();
      },
    );
    final deck = cubit.state as DeckBuilderReady;
    expect(asked, containsAll([for (final e in deck.entries) e.cardId]));
    expect(asked, contains(deck.leaderId));

    final stats = find.byKey(const ValueKey('corsair_decks_stats_panel'));
    expect(stats, findsNothing);
    await tester.tap(find.byKey(const ValueKey('corsair_decks_stats_button')));
    await tester.pumpAndSettle();
    expect(stats, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('corsair_decks_stats_close')));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_leader_details')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('corsair_decks_card_details')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters card pool by search query and type chips', (
    tester,
  ) async {
    await pumpBuilder(tester);

    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_filters_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_decks_type_event')));
    await tester.pumpAndSettle();
    expect(find.text('Flare Volley'), findsWidgets);
    expect(
      find.byKey(const ValueKey('corsair_decks_pool_tile_EX01-002')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('corsair_decks_type_all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_decks_filters_done')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('corsair_decks_search_field')),
      'Ignis',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('corsair_decks_pool_tile_EX01-014')),
      findsOneWidget,
    );
  });

  testWidgets('supports New Deck, Leader Picker, and Import/Export dialogs', (
    tester,
  ) async {
    await pumpBuilder(tester);

    // New Deck -> Blue
    await tester.tap(find.byKey(const ValueKey('corsair_decks_more_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('corsair_decks_new_button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_new_color_blue')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('corsair_decks_unsaved_chip')),
      findsOneWidget,
    );

    // Import / Export -> import Green starter text
    await tester.tap(find.byKey(const ValueKey('corsair_decks_more_button')));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_import_export_button')),
    );
    await tester.pumpAndSettle();
    final greenText = formatDeckListText(buildStarterDeck(.green));
    await tester.enterText(
      find.byKey(const ValueKey('corsair_decks_import_export_field')),
      greenText,
    );
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_apply_import_button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Not saved'), findsOneWidget);
    expect(find.textContaining('EX01-015'), findsWidgets);

    // Leader Picker -> switch to Red Leader -> color mismatch issues appear
    await tester.tap(find.byKey(const ValueKey('corsair_decks_leader_picker')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('corsair_decks_leader_option_EX01-001')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('color(s) do not match'), findsWidgets);
  });

  testWidgets('shows failure screen and retries successfully', (tester) async {
    final repo = FakeDeckRepository(
      catalog: catalog,
      clock: () => fixedTime,
      listError: ApiError(code: .networkError, message: 'Server unreachable.'),
    );
    await pumpBuilder(tester, repository: repo);
    expect(find.text('Server unreachable.'), findsOneWidget);

    repo.listError = null;
    await tester.tap(find.byKey(const ValueKey('corsair_decks_retry_button')));
    await tester.pumpAndSettle();
    expect(find.text('50/50 Legal · Saved'), findsOneWidget);
  });

  for (final (brightness, seed, size, label) in [
    (Brightness.light, 0xFF1565C0, const Size(390, 844), 'light compact blue'),
    (Brightness.dark, 0xFF1565C0, const Size(1280, 800), 'dark expanded blue'),
    (
      Brightness.light,
      0xFF8E24AA,
      const Size(1280, 800),
      'light expanded purple',
    ),
    (Brightness.dark, 0xFF2E7D32, const Size(390, 844), 'dark compact green'),
  ]) {
    testWidgets('meets accessibility guidelines ($label)', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpBuilder(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        onPlaySolo: (_) {},
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }

  testWidgets(
    'clones deck, opens Test Hand dialog, and filters by pack/keyword',
    (tester) async {
      final merged = buildDefaultCorsairCatalog();
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = FakeDeckRepository(catalog: merged, clock: () => fixedTime);
      final cubit = DeckBuilderCubit(repository: repo, catalog: merged);
      addTearDown(cubit.close);
      unawaited(cubit.load());

      await tester.pumpWidget(
        RealmApp(
          title: 'Example Realm',
          branding: VenueBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF3949AB,
          ),
          home: RealmPage(
            child: BlocProvider.value(
              value: cubit,
              child: DeckBuilderScreen(catalog: merged),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // EX02 starter deck is on offer immediately.
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_selector_strip')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(
          const ValueKey('corsair_decks_deck_chip_starter-ex02-tidebreak'),
        ),
        findsOneWidget,
      );

      // Select EX02 starter deck and filter card pool by EX02 + Evasive.
      final ex02DeckChip = find.byKey(
        const ValueKey('corsair_decks_deck_chip_starter-ex02-tidebreak'),
      );
      await tester.ensureVisible(ex02DeckChip);
      await tester.pumpAndSettle();
      await tester.tap(ex02DeckChip);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_filters_button')),
      );
      await tester.pumpAndSettle();
      final ex02PackChip = find.byKey(
        const ValueKey('corsair_decks_pack_$ex02PackId'),
      );
      await tester.ensureVisible(ex02PackChip);
      await tester.pumpAndSettle();
      await tester.tap(ex02PackChip);
      await tester.pumpAndSettle();
      final evasiveChip = find.byKey(
        const ValueKey('corsair_decks_keyword_evasive'),
      );
      await tester.ensureVisible(evasiveChip);
      await tester.pumpAndSettle();
      await tester.tap(evasiveChip);
      await tester.pumpAndSettle();
      expect(
        (cubit.state as DeckBuilderReady)
            .filteredPool(merged)
            .every(
              (c) =>
                  merged.packIdFor(c.id) == ex02PackId &&
                  c.keywords.contains(CardKeyword.evasive),
            ),
        isTrue,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_filters_done')),
      );
      await tester.pumpAndSettle();

      // Clone active deck into unsaved copy.
      await tester.tap(find.byKey(const ValueKey('corsair_decks_more_button')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_clone_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_unsaved_chip')),
        findsOneWidget,
      );
      expect(
        (cubit.state as DeckBuilderReady).draftName,
        'Tidebreak Wayfarers (Copy)',
      );

      // Launch Opening Hand Simulator dialog.
      await tester.tap(find.byKey(const ValueKey('corsair_decks_more_button')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_test_hand_button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Opening Hand Simulator'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_hand_close_button')),
      );
      await tester.pumpAndSettle();
    },
  );

  testWidgets('a cost or a counter under the mouse dims the other cards', (
    tester,
  ) async {
    final cubit = await pumpBuilder(tester, size: const Size(1920, 1400));
    final deck = (cubit.state as DeckBuilderReady).entries;
    Set<String> bright() => {
      for (final entry in deck)
        if (tester
                .widget<AnimatedOpacity>(
                  find
                      .descendant(
                        of: find.byKey(
                          ValueKey('corsair_decks_deck_row_${entry.cardId}'),
                        ),
                        matching: find.byType(AnimatedOpacity),
                      )
                      .first,
                )
                .opacity ==
            1)
          entry.cardId,
    };
    Set<String> where(DeckHighlight highlight) => {
      for (final entry in deck)
        if (highlight.holds(catalog[entry.cardId])) entry.cardId,
    };
    final all = {for (final entry in deck) entry.cardId};
    expect(bright(), all);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    for (final (key, highlight) in const [
      ('corsair_decks_cost_count_2', CostHighlight(2)),
      ('corsair_decks_cost_label_4', CostHighlight(4)),
      ('corsair_decks_counter_1000', CounterHighlight(1000)),
      ('corsair_decks_counter_0', CounterHighlight(0)),
    ]) {
      await mouse.moveTo(tester.getCenter(find.byKey(ValueKey(key))));
      await tester.pumpAndSettle();
      expect(where(highlight), isNotEmpty);
      expect(where(highlight), isNot(all));
      expect(bright(), where(highlight), reason: key);
    }
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(bright(), all);
  });

  testWidgets('a kept highlight stays when the deck is saved, not for the '
      'next new deck', (tester) async {
    final cubit = await pumpBuilder(tester, size: const Size(1920, 1400));
    bool isAnyDim() => tester
        .widgetList<AnimatedOpacity>(
          find.descendant(
            of: find.byType(HighlightedCard),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .any((fade) => fade.opacity == 0.25);
    final starter = newDeckChoices(catalog).first;
    cubit.createNewDeck(starter);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('corsair_decks_counter_1000')));
    await tester.pumpAndSettle();
    expect(isAnyDim(), isTrue);
    expect(await cubit.saveActiveDeck(), isTrue);
    await tester.pumpAndSettle();
    expect(isAnyDim(), isTrue);

    cubit.createNewDeck(starter);
    await tester.pumpAndSettle();
    expect(isAnyDim(), isFalse);
    await tester.tap(find.byKey(const ValueKey('corsair_decks_counter_1000')));
    await tester.pumpAndSettle();
    expect(isAnyDim(), isTrue);
    cubit.createNewDeck(newDeckChoices(catalog).last);
    await tester.pumpAndSettle();
    expect(isAnyDim(), isFalse);
  });
}
