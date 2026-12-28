import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_decks/src/ui/deck_dialogs.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

void main() {
  final defaultCatalog = buildDefaultCorsairCatalog();
  final starterCatalog = buildStarterCatalog();

  Future<void> pumpDialogHost(
    WidgetTester tester, {
    required Future<void> Function(BuildContext context) onOpen,
    Brightness brightness = .light,
    int seed = 0xFF1565C0,
    Size size = const Size(1280, 800),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: VenueBranding(name: 'Example Arena', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: Center(
            child: Builder(
              builder: (context) => RealmButton(
                key: const ValueKey('open_dialog_button'),
                onPressed: () => onOpen(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('filterLeaders', () {
    final leaders = [
      CardDefinition(
        id: 'TST-L02',
        name: 'Harbor Tactician',
        type: .leader,
        colors: const {.blue, .green},
        power: 5000,
        life: 4,
        keywords: const {.doubleAttack},
        traits: const ['Guild', 'Navigator'],
        effectText: 'Draw 1 card when attacking.',
      ),
      CardDefinition(
        id: 'TST-L01',
        name: 'Ember Captain',
        type: .leader,
        colors: const {.red},
        power: 5000,
        life: 5,
        keywords: const {.rush},
        traits: const ['Fleet', 'Vanguard'],
        effectText: 'Give +1000 power to an ally.',
      ),
      CardDefinition(
        id: 'TST-L03',
        name: 'Storm Warden',
        type: .leader,
        colors: const {.blue},
        power: 5000,
        life: 5,
        traits: const ['Watch'],
        effectText: 'Rest an opposing Character.',
      ),
    ];

    test('returns leaders sorted by ID when unfiltered', () {
      final result = filterLeaders(leaders);
      expect(result.map((c) => c.id), ['TST-L01', 'TST-L02', 'TST-L03']);
    });

    test('matches name, ID, trait, keyword label, and effect text', () {
      expect(filterLeaders(leaders, query: 'EMBER').map((c) => c.id), [
        'TST-L01',
      ]);
      expect(filterLeaders(leaders, query: 'tst-l03').map((c) => c.id), [
        'TST-L03',
      ]);
      expect(filterLeaders(leaders, query: 'navigator').map((c) => c.id), [
        'TST-L02',
      ]);
      expect(filterLeaders(leaders, query: 'double attack').map((c) => c.id), [
        'TST-L02',
      ]);
      expect(
        filterLeaders(
          leaders,
          query: 'swift',
          words: const GameWords(keywordNames: {.doubleAttack: 'Swift'}),
        ).map((c) => c.id),
        ['TST-L02'],
      );
      expect(filterLeaders(leaders, query: 'opposing').map((c) => c.id), [
        'TST-L03',
      ]);
    });

    test('combines color and query filters and returns empty on mismatch', () {
      expect(
        filterLeaders(leaders, query: 'draw', color: .blue).map((c) => c.id),
        ['TST-L02'],
      );
      expect(filterLeaders(leaders, query: 'draw', color: .red), isEmpty);
      expect(filterLeaders(leaders, color: .yellow), isEmpty);
    });
  });

  group('summarizeDeckImportInput', () {
    test('returns empty for blank, whitespace, and comment-only input', () {
      expect(summarizeDeckImportInput('').kind, DeckImportInputKind.empty);
      expect(
        summarizeDeckImportInput('   \n\t ').kind,
        DeckImportInputKind.empty,
      );
      expect(
        summarizeDeckImportInput('# header\n// comment\n').kind,
        DeckImportInputKind.empty,
      );
    });

    test('counts valid entries with mixed-case x and spaces', () {
      final summary = summarizeDeckImportInput(
        '# comment\n1 x EX01-001\n4XEX01-002\n2xEX01-003\n',
      );
      expect(summary.kind, DeckImportInputKind.decklistText);
      expect(summary.totalCards, 7);
      expect(summary.entryLines, 3);
      expect(summary.invalidLines, 0);
      expect(summary.errorMessage, isNull);
    });

    test('tracks malformed and zero-count lines as unrecognized', () {
      final summary = summarizeDeckImportInput(
        '1xEX01-001\n0xEX01-002\nbad line\n3xEX01-003\n',
      );
      expect(summary.kind, DeckImportInputKind.decklistText);
      expect(summary.totalCards, 4);
      expect(summary.entryLines, 2);
      expect(summary.invalidLines, 2);
    });

    test('summarizes valid CSR1 share code', () {
      final code = encodeDeckShareCode(buildStarterDeck(.red));
      final summary = summarizeDeckImportInput(code);
      expect(summary.kind, DeckImportInputKind.shareCode);
      expect(summary.totalCards, 51);
      expect(summary.invalidLines, 0);
      expect(summary.errorMessage, isNull);
    });

    test('reports invalid and unsupported share codes', () {
      final wrongVersion = summarizeDeckImportInput('CSR2.abc');
      expect(wrongVersion.kind, DeckImportInputKind.invalidShareCode);
      expect(wrongVersion.errorMessage, isNotEmpty);

      final malformed = summarizeDeckImportInput('CSR1.!!!');
      expect(malformed.kind, DeckImportInputKind.invalidShareCode);
      expect(malformed.errorMessage, isNotEmpty);
    });
  });

  group('showNewDeckDialog', () {
    testWidgets(
      'shows all 6 starter colors with leader stats and pops choice',
      (tester) async {
        NewDeckChoice? result;
        await pumpDialogHost(
          tester,
          onOpen: (context) async {
            result = await showNewDeckDialog(context, defaultCatalog);
          },
        );

        await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('corsair_decks_new_deck_dialog')),
          findsOneWidget,
        );
        for (final color in CardColor.values) {
          expect(
            find.byKey(ValueKey('corsair_decks_new_color_${color.name}')),
            findsOneWidget,
          );
          expect(
            find.textContaining(buildStarterDeck(color).name),
            findsOneWidget,
          );
        }
        expect(find.textContaining('Life 5'), findsNWidgets(6));
        expect(find.textContaining('Power 5000'), findsNWidgets(6));

        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_new_color_green')),
        );
        await tester.pumpAndSettle();
        expect(
          result,
          isA<NewDeckFromStarter>().having(
            (c) => c.starter.id,
            'deck',
            'green',
          ),
        );
        expect(
          find.byKey(const ValueKey('corsair_decks_new_bot_random')),
          findsNothing,
        );
      },
    );

    testWidgets('shows the starter decks of a pack', (tester) async {
      final lanterns = buildDefaultCorsairCatalog(customPack: lanternPack());
      await pumpDialogHost(
        tester,
        onOpen: (context) => showNewDeckDialog(context, lanterns),
      );
      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('starter deck'), findsOneWidget);
      expect(find.textContaining('Lights'), findsOneWidget);
      expect(find.textContaining('Warden'), findsOneWidget);
      expect(find.textContaining('Starter'), findsNothing);
      expect(find.textContaining('Wick 9'), findsNWidgets(2));
      expect(find.textContaining('Life'), findsNothing);
    });

    testWidgets('offers to let the bot build one', (tester) async {
      NewDeckChoice? result;
      await pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showNewDeckDialog(
            context,
            defaultCatalog,
            hasBot: true,
          );
        },
      );
      for (final (name, picksLeader) in [('random', false), ('leader', true)]) {
        await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('corsair_decks_new_bot_$name')));
        await tester.pumpAndSettle();
        expect(
          result,
          isA<NewDeckFromBot>().having(
            (c) => c.picksLeader,
            'picksLeader',
            picksLeader,
          ),
        );
      }
    });

    testWidgets('cancel resolves null', (tester) async {
      NewDeckChoice? result = const NewDeckFromBot(picksLeader: false);
      await pumpDialogHost(
        tester,
        onOpen: (context) async {
          result = await showNewDeckDialog(context, defaultCatalog);
        },
      );

      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_new_deck_cancel')),
      );
      await tester.pumpAndSettle();
      expect(result, isNull);
    });
  });

  group('showLeaderPickerDialog', () {
    testWidgets('offers only the Leaders that it is given', (tester) async {
      await pumpDialogHost(
        tester,
        onOpen: (context) => showLeaderPickerDialog(
          context,
          catalog: defaultCatalog,
          selectedLeaderId: '',
          leaders: [defaultCatalog.require('EX02-001')],
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('EX02-001'), findsWidgets);
      expect(find.textContaining('EX01-001'), findsNothing);
    });

    testWidgets('shows pack badges only for multi-pack catalogs', (
      tester,
    ) async {
      await pumpDialogHost(
        tester,
        onOpen: (context) => showLeaderPickerDialog(
          context,
          catalog: defaultCatalog,
          selectedLeaderId: 'EX01-001',
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();

      expect(find.text('Selected'), findsOneWidget);
      expect(find.text(starterPackId), findsWidgets);
      expect(find.text('Crimson Fleet'), findsWidgets);
      expect(find.textContaining('Give up to 1 of your Leader'), findsWidgets);

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_leader_cancel')),
      );
      await tester.pumpAndSettle();

      await pumpDialogHost(
        tester,
        onOpen: (context) => showLeaderPickerDialog(
          context,
          catalog: starterCatalog,
          selectedLeaderId: 'EX01-001',
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();

      expect(find.text(starterPackId), findsNothing);
    });

    testWidgets('filters by search and color, supports clear and selection', (
      tester,
    ) async {
      final totalLeaders = defaultCatalog.manifest.cards
          .where((c) => c.type == .leader)
          .length;
      String? picked;
      await pumpDialogHost(
        tester,
        onOpen: (context) async {
          picked = await showLeaderPickerDialog(
            context,
            catalog: defaultCatalog,
            selectedLeaderId: 'EX01-001',
          );
        },
      );

      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Showing $totalLeaders of $totalLeaders leaders'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('corsair_decks_leader_search_field')),
        'Navigator',
      );
      await tester.pumpAndSettle();
      expect(find.text('Showing 1 of $totalLeaders leaders'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('corsair_decks_leader_option_EX01-015')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_leader_color_red')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_leader_empty')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_leader_clear_filters')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Showing $totalLeaders of $totalLeaders leaders'),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_leader_option_EX01-015')),
      );
      await tester.pumpAndSettle();
      expect(picked, 'EX01-015');
    });

    testWidgets('close resolves null', (tester) async {
      String? picked = 'EX01-001';
      await pumpDialogHost(
        tester,
        onOpen: (context) async {
          picked = await showLeaderPickerDialog(
            context,
            catalog: starterCatalog,
            selectedLeaderId: 'EX01-001',
          );
        },
      );

      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_leader_cancel')),
      );
      await tester.pumpAndSettle();
      expect(picked, isNull);
    });
  });

  group('showImportExportDialog', () {
    testWidgets(
      'updates live summary, handles clear, and copies to clipboard',
      (tester) async {
        final copiedValues = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<dynamic, dynamic>;
                copiedValues.add(args['text'] as String);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final redDeck = buildStarterDeck(.red);
        final redCode = encodeDeckShareCode(redDeck);
        await pumpDialogHost(
          tester,
          onOpen: (context) => showImportExportDialog(
            context,
            initialText: formatDeckListText(redDeck),
            initialShareCode: redCode,
            onImport: (_) => DeckParseResult(),
          ),
        );

        await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
        await tester.pumpAndSettle();

        expect(find.text('51 cards'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_copy_code_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Copied share code to clipboard.'), findsOneWidget);
        expect(copiedValues.last, redCode);

        await tester.enterText(
          find.byKey(const ValueKey('corsair_decks_import_export_field')),
          '1xEX01-001\nnot-a-line\n',
        );
        await tester.pumpAndSettle();
        expect(find.text('1 card'), findsOneWidget);
        expect(find.text('1 line'), findsOneWidget);
        expect(find.text('1 unrecognized'), findsOneWidget);
        expect(find.text('Copied share code to clipboard.'), findsNothing);

        await tester.enterText(
          find.byKey(const ValueKey('corsair_decks_import_export_field')),
          'CSR2.invalid',
        );
        await tester.pumpAndSettle();
        expect(find.text('Invalid share code'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('corsair_decks_import_export_field')),
          redCode,
        );
        await tester.pumpAndSettle();
        expect(find.text('Share Code (CSR1)'), findsNWidgets(2));
        expect(find.text('51 cards'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('corsair_decks_clear_text_button')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Empty'), findsOneWidget);
        final copyTextButton = tester.widget<RealmButton>(
          find.byKey(const ValueKey('corsair_decks_copy_text_button')),
        );
        expect(copyTextButton.onPressed, isNull);
      },
    );

    testWidgets('pops on clean import and caps displayed issues at 8', (
      tester,
    ) async {
      final redDeck = buildStarterDeck(.red);
      final manyIssues = [
        for (var i = 1; i <= 10; i++)
          DeckValidationIssue(code: .unknownCard, message: 'Issue $i'),
      ];
      var succeed = false;

      await pumpDialogHost(
        tester,
        onOpen: (context) => showImportExportDialog(
          context,
          initialText: formatDeckListText(redDeck),
          onImport: (_) => succeed
              ? DeckParseResult(deck: redDeck)
              : DeckParseResult(issues: manyIssues),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_apply_import_button')),
      );
      await tester.pumpAndSettle();
      expect(find.text('10 issues'), findsOneWidget);
      expect(find.text('• Issue 8'), findsOneWidget);
      expect(find.text('• Issue 9'), findsNothing);
      expect(find.text('+2 more issues'), findsOneWidget);

      succeed = true;
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_apply_import_button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_import_export_dialog')),
        findsNothing,
      );
    });
  });

  for (final (brightness, seed, size, label) in [
    (Brightness.light, 0xFF1565C0, const Size(1280, 800), 'light desktop'),
    (Brightness.dark, 0xFF2E7D32, const Size(390, 844), 'dark mobile'),
  ]) {
    testWidgets('renders all 3 dialogs cleanly ($label)', (tester) async {
      final redDeck = buildStarterDeck(.red);
      final redCode = encodeDeckShareCode(redDeck);

      // New Deck
      await pumpDialogHost(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        onOpen: (context) => showNewDeckDialog(context, defaultCatalog),
      );
      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_new_deck_dialog')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_new_deck_cancel')),
      );
      await tester.pumpAndSettle();

      // Leader Picker
      await pumpDialogHost(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        onOpen: (context) => showLeaderPickerDialog(
          context,
          catalog: defaultCatalog,
          selectedLeaderId: 'EX01-001',
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_leader_dialog')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey('corsair_decks_leader_cancel')),
      );
      await tester.pumpAndSettle();

      // Import / Export
      await pumpDialogHost(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        onOpen: (context) => showImportExportDialog(
          context,
          initialText: formatDeckListText(redDeck),
          initialShareCode: redCode,
          onImport: (_) => DeckParseResult(),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_dialog_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('corsair_decks_import_export_dialog')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
