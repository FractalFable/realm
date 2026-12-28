import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

/// With the real letters, because those of tests are far too wide to say what
/// fits.
Future<void> _loadFonts() async {
  final loader = FontLoader(RealmTexts.sans);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(
      rootBundle.load('packages/realm_ui/fonts/RealmSans-$weight.ttf'),
    );
  }
  await loader.load();
}

Finder _key(String name) => find.byKey(ValueKey('corsair_lists_$name'));

void main() {
  setUpAll(_loadFonts);
  final catalog = buildDefaultCorsairCatalog();
  final pricedCatalog = CardCatalog.fromManifest(
    CardPackManifest.fromJson({
      ...catalog.manifest.toJson(),
      'prices': const {
        'source': 'An example market on 1 May, for normal English cards.',
        'currency': '€',
        'cards': {'EX01-001': 100, 'EX01-002': 123456, 'EX01-003': 5},
      },
    }),
  );
  final filled = CardLists(const {
    'EX01-001': CardCounts(owned: 1),
    'EX01-002': CardCounts(owned: 1, wanted: 3, toBuy: 2),
    'EX01-003': CardCounts(wanted: 1),
    'GONE-9': CardCounts(toBuy: 1),
  });

  Future<CardListsCubit> pump(
    WidgetTester tester,
    FakeCardListRepository lists, {
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    Widget? child,
    CardCatalog? cards,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final cubit = CardListsCubit(lists);
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          title: 'Example',
          brightness: brightness,
          branding: AppBranding(name: 'Example', primaryColorArgb: seed),
          home: RealmPage(
            child:
                child ??
                CardListsScreen(
                  catalog: cards ?? catalog,
                  onOpenCatalog: () {},
                ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  testWidgets('a wanted card goes to the buy list and is then owned', (
    tester,
  ) async {
    final lists = FakeCardListRepository(filled);
    await pump(tester, lists);
    expect(find.text('Want (4)'), findsOneWidget);
    await tester.tap(_key('buy_want_EX01-003'));
    await tester.pumpAndSettle();
    expect(find.text('Want (3)'), findsOneWidget);
    expect(find.text('Buy (4)'), findsOneWidget);

    await tester.tap(_key('tab_buy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not in the cards loaded now'), findsOneWidget);
    await tester.tap(_key('got_one_buy_EX01-003'));
    await tester.tap(_key('got_all_buy_EX01-002'));
    await tester.pumpAndSettle();
    expect(lists.remote.lists['EX01-003'], const CardCounts(owned: 1));
    expect(
      lists.remote.lists['EX01-002'],
      const CardCounts(owned: 3, wanted: 3),
    );
  });

  testWidgets('a list can be copied and cleared, but only after asking', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final lists = FakeCardListRepository(filled);
    await pump(tester, lists);
    await tester.tap(_key('tab_buy'));
    await tester.pumpAndSettle();
    await tester.tap(_key('copy_buy'));
    await tester.pumpAndSettle();
    // The form that Cardmarket reads. A card without a name is still there.
    expect(copied, '2 ${catalog['EX01-002']!.name} EX01-002\n1 GONE-9');
    expect(find.textContaining('wants list on Cardmarket'), findsOneWidget);

    await tester.tap(_key('clear_buy'));
    await tester.pumpAndSettle();
    await tester.tap(_key('clear_cancel'));
    await tester.pumpAndSettle();
    expect(lists.remote.lists, filled);
    await tester.tap(_key('clear_buy'));
    await tester.pumpAndSettle();
    await tester.tap(_key('clear_confirm'));
    await tester.pumpAndSettle();
    expect(_key('empty_buy'), findsOneWidget);
    expect(
      lists.remote.lists['EX01-002'],
      const CardCounts(owned: 1, wanted: 3),
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('failed, empty, refused, and not sent look different', (
    tester,
  ) async {
    final lists = FakeCardListRepository()
      ..remote.error = ApiError(code: .internalError, message: 'Broken.');
    final cubit = await pump(tester, lists);
    expect(find.text('Could not load your lists.'), findsOneWidget);
    lists.remote.error = null;
    await tester.tap(_key('retry'));
    await tester.pumpAndSettle();
    expect(_key('empty_want'), findsOneWidget);
    expect(_key('notice'), findsNothing);
    for (final (state, text) in [
      (CardListsReady(filled, isSynced: false), 'Saved on this device.'),
      (CardListsReady(filled, problem: 'Too many.'), 'Too many.'),
      (
        CardListsReady(filled, isSynced: false, moveProblem: 'It is full.'),
        'Some cards are only on this device. It is full.',
      ),
    ]) {
      cubit.emit(state);
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
    }
    cubit.emit(CardListsReady(filled, isSynced: false));
    await tester.pumpAndSettle();
    await tester.tap(_key('send'));
    await tester.pumpAndSettle();
    expect(_key('notice'), findsNothing);
  });

  testWidgets('the details of a card change its three numbers', (tester) async {
    final lists = FakeCardListRepository();
    await pump(
      tester,
      lists,
      child: CardCountsEditor(card: catalog['EX01-002']!),
    );
    await tester.tap(_key('card_owned_more'));
    await tester.tap(_key('card_owned_more'));
    await tester.tap(_key('card_wanted_more'));
    await tester.tap(_key('card_to_buy_more'));
    await tester.pumpAndSettle();
    await tester.tap(_key('card_owned_less'));
    await tester.pumpAndSettle();
    expect(
      lists.remote.lists['EX01-002'],
      const CardCounts(owned: 1, wanted: 1, toBuy: 1),
    );
  });

  Widget opener(DeckList deck, [CardCatalog? cards]) => Builder(
    builder: (context) => RealmButton(
      onPressed: () => unawaited(
        showMissingCardsDialog(context, deck: deck, catalog: cards ?? catalog),
      ),
      child: const Text('Open'),
    ),
  );

  testWidgets('what a deck is missing goes on the buy list', (tester) async {
    final deck = buildStarterDeck(.red);
    final lists = FakeCardListRepository(
      CardLists({deck.leaderId: const CardCounts(owned: 1)}),
    );
    await pump(tester, lists, child: opener(deck));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('needs 50 more copies'), findsOneWidget);
    await tester.tap(_key('missing_buy'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('are on your buy list'), findsOneWidget);
    expect(lists.remote.lists.counts.values.fold(0, (n, c) => n + c.toBuy), 50);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('prices show for each card and for a whole list', (tester) async {
    final lists = FakeCardListRepository(filled);
    await pump(tester, lists, cards: pricedCatalog);
    expect(find.textContaining('about €3,703.73'), findsOneWidget);
    expect(find.textContaining('EX01-002 • €1,234.56 each'), findsOneWidget);
    expect(find.textContaining('EX01-003 • €0.05'), findsOneWidget);
    expect(find.textContaining('An example market'), findsOneWidget);
    await tester.tap(_key('tab_buy'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('€2,469.12, without 1 copy that has no price'),
      findsOneWidget,
    );

    await pump(tester, lists);
    expect(find.textContaining('€'), findsNothing);
    expect(find.textContaining('price'), findsNothing);
  });

  testWidgets('the details of a card show its price', (tester) async {
    final prices = pricedCatalog.manifest.prices;
    for (final (id, text) in [
      ('EX01-002', '€1,234.56'),
      ('EX01-004', 'Not known'),
    ]) {
      await pump(
        tester,
        FakeCardListRepository(),
        child: CardCountsEditor(card: catalog[id]!, prices: prices),
      );
      expect(find.text(text), findsOneWidget);
    }
    await pump(
      tester,
      FakeCardListRepository(),
      child: CardCountsEditor(card: catalog['EX01-002']!),
    );
    expect(_key('card_price'), findsNothing);
  });

  testWidgets('missing cards can be copied', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final deck = buildStarterDeck(.red);
    final second = deck.mainDeck.first;
    await pump(
      tester,
      FakeCardListRepository(
        CardLists({
          deck.leaderId: const CardCounts(owned: 1),
          second.cardId: const CardCounts(owned: 1),
        }),
      ),
      child: opener(deck),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(_key('missing_copy'));
    await tester.pumpAndSettle();
    final lines = copied!.split('\n');
    // Only what is missing, and the dialog stays for the next step.
    expect(lines, hasLength(deck.mainDeck.length));
    expect(
      lines,
      contains(
        '${second.count - 1} ${catalog[second.cardId]!.name} ${second.cardId}',
      ),
    );
    expect(_key('missing_buy'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('missing cards show what they cost', (tester) async {
    final deck = buildStarterDeck(.red);
    await pump(
      tester,
      FakeCardListRepository(
        CardLists({
          for (final id in {
            deck.leaderId,
            for (final entry in deck.mainDeck) entry.cardId,
          })
            if (id != 'EX01-003') id: const CardCounts(owned: 4),
        }),
      ),
      child: opener(deck, pricedCatalog),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final copies = deck.mainDeck
        .singleWhere((entry) => entry.cardId == 'EX01-003')
        .count;
    expect(copies, greaterThan(1));
    expect(
      find.text('To buy: about €0.${'${copies * 5}'.padLeft(2, '0')}.'),
      findsOneWidget,
    );
    expect(find.textContaining('€0.05 each'), findsOneWidget);
  });

  for (final (size, textScale) in const [
    (Size(320, 443), 1.0),
    (Size(320, 443), 2.0),
    (Size(578, 316), 2.0),
    (Size(390, 719), 1.0),
    (Size(1190, 740), 2.0),
  ]) {
    testWidgets('everything fits in $size with text x$textScale', (
      tester,
    ) async {
      await pump(
        tester,
        FakeCardListRepository(filled),
        size: size,
        textScale: textScale,
        cards: pricedCatalog,
      );
      for (final tab in ['want', 'buy', 'owned']) {
        await tester.tap(_key('tab_$tab'));
        await tester.pumpAndSettle();
        await tester.drag(_key('scroll_$tab'), const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(_key('owned_EX01-002_more').hitTestable(), findsOneWidget);

      await pump(
        tester,
        FakeCardListRepository(),
        size: size,
        textScale: textScale,
        child: opener(buildStarterDeck(.red), pricedCatalog),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_key('missing_buy').hitTestable(), findsOneWidget);
    });
  }

  for (final brightness in Brightness.values) {
    for (final seed in [0xFF1565C0, 0xFFF9A825]) {
      testWidgets('is accessible, $brightness, $seed', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(
          tester,
          FakeCardListRepository(filled),
          brightness: brightness,
          seed: seed,
          cards: pricedCatalog,
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }
}
