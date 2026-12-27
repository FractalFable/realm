import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

void main() {
  final catalog = buildDefaultCorsairCatalog();
  late String? copied;

  Future<TableCubit> pump(
    WidgetTester tester,
    Size size, {
    Brightness brightness = .light,
    int color = 0xFF6B2D5C,
  }) async {
    copied = null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    final cubit = TableCubit(
      catalog: catalog,
      matchLogs: MatchLogStore(MemoryAppStorage()),
    );
    addTearDown(cubit.close);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: color),
        home: BlocProvider.value(value: cubit, child: const GameTableScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  for (final (size, brightness, color) in [
    (const Size(1280, 800), Brightness.light, 0xFF6B2D5C),
    (const Size(360, 640), Brightness.dark, 0xFF1D4ED8),
  ]) {
    testWidgets('gives the log of the match with a note ($size $brightness)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final cubit = await pump(
        tester,
        size,
        brightness: brightness,
        color: color,
      );
      if (_key('corsair_table_menu').evaluate().isNotEmpty) {
        await tester.tap(_key('corsair_table_menu'));
        await tester.pumpAndSettle();
      }
      await tester.tap(_key('corsair_report_problem'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      expect(_key('corsair_report_all'), findsNothing);

      await tester.enterText(_key('corsair_report_note'), 'It is stuck.');
      await tester.tap(_key('corsair_report_save'));
      await tester.pumpAndSettle();
      expect(_key('corsair_report_dialog'), findsNothing);
      // Files can only be saved in a browser.
      final log = MatchRecord.fromJson(
        jsonDecode(copied!) as Map<String, Object?>,
      );
      expect(log.note, 'It is stuck.');
      expect(log.table, isNotNull);
      expect(log.record.toJson(), cubit.localReplayRecord!.toJson());
      handle.dispose();
    });
  }

  for (final (size, hasButton) in const [
    (Size(1920, 945), true),
    (Size(1652, 800), true),
    (Size(1280, 800), false),
    (Size(360, 640), false),
  ]) {
    testWidgets('a moment can be marked and is in the file ($size)', (
      tester,
    ) async {
      final cubit = await pump(tester, size);
      await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
      await tester.pumpAndSettle();
      expect(
        _key('corsair_mark_moment'),
        hasButton ? findsOneWidget : findsNothing,
      );
      if (!hasButton) {
        await tester.tap(_key('corsair_table_menu'));
        await tester.pumpAndSettle();
      }
      await tester.tap(_key('corsair_mark_moment'));
      await tester.pumpAndSettle();
      expect(find.text('Marked for your report.'), findsOneWidget);
      expect(cubit.marks, hasLength(1));

      await cubit.submitAction(const MulliganAction(keepHand: true));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pumpAndSettle();
      expect(cubit.marks, hasLength(2));
      showReportProblemDialog(
        tester.element(find.byType(GameTableScreen)),
        cubit: cubit,
      ).ignore();
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('corsair_report_marks')).data,
        startsWith('You marked 2 moments, in turn '),
      );
      // It is a letter there.
      await tester.showKeyboard(_key('corsair_report_note'));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      expect(cubit.marks, hasLength(2));
    });
  }

  testWidgets('saves files, also one with all matches', (tester) async {
    final cubit = await pump(tester, const Size(1280, 800));
    const goFirst = ChooseTurnOrderAction(goFirst: true);
    await cubit.submitAction(goFirst);
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await cubit.submitAction(goFirst);
    await tester.pumpAndSettle();
    final saved = <String, String>{};
    Future<void> open() async {
      final context = tester.element(find.byType(GameTableScreen));
      showReportProblemDialog(
        context,
        cubit: cubit,
        saveFile: ({required name, required text, required type}) {
          saved[name] = text;
          return true;
        },
      ).ignore();
      await tester.pumpAndSettle();
    }

    // One that has not begun is not among them.
    await cubit.startGoldfish(playerDeck: buildStarterDeck(.red));
    await open();
    expect(find.text('Save the last 2 matches'), findsOneWidget);
    await tester.tap(_key('corsair_report_cancel'));
    await tester.pumpAndSettle();
    await cubit.submitAction(goFirst);

    await open();
    expect(find.text('Save the last 3 matches'), findsOneWidget);
    await tester.tap(_key('corsair_report_all'));
    await tester.pumpAndSettle();
    await open();
    await tester.tap(_key('corsair_report_save'));
    await tester.pumpAndSettle();
    expect(copied, isNull);
    final [all, one] = [
      for (final text in saved.values)
        matchLogsFromJson(jsonDecode(text) as Map<String, Object?>),
    ];
    expect(all, hasLength(3));
    expect(one.single.id, all.last.id);
    expect(saved.keys.last, matches(r'^corsair-match-\d{4}-[\d-]+\.json$'));
  });

  testWidgets('an online match gives a text that says which one it was', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 800));
    final repository = FakeMatchSessionRepository();
    addTearDown(repository.dispose);
    final cubit = TableCubit(catalog: catalog, onlineRepository: repository);
    addTearDown(cubit.close);
    final state = GameEngine(catalog)
        .createMatch(
          matchId: 'online-7',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.blue),
          seed: 1,
        )
        .valueOrNull!;
    await cubit.joinOnlineMatch(matchId: 'online-7');
    repository.emit(
      MatchSnapshotMessage(
        state: projectGameState(state, .p1),
        p1Handle: 'Ann',
        p2Handle: 'Ben',
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(GameTableScreen));
    showReportProblemDialog(context, cubit: cubit).ignore();
    await tester.pumpAndSettle();
    await tester.enterText(_key('corsair_report_note'), 'It is stuck.');
    await tester.tap(_key('corsair_report_save'));
    await tester.pumpAndSettle();
    expect(copied, 'Match online-7, turn 0, after action 0\nIt is stuck.');
  });

  testWidgets('a match log can be watched as a replay', (tester) async {
    final cubit = await pump(tester, const Size(1280, 800));
    await cubit.submitAction(const ChooseTurnOrderAction(goFirst: true));
    final log = cubit.matchLog()!;
    await cubit.loadReplay(record: log.record);
    await tester.pumpAndSettle();
    expect(_key('corsair_report_problem'), findsNothing);
    await tester.tap(find.byTooltip('Import Replay JSON'));
    await tester.pumpAndSettle();
    await tester.enterText(
      _key('corsair_import_replay_field'),
      jsonEncode(matchLogsToJson([log])),
    );
    await tester.tap(_key('corsair_import_replay_submit'));
    await tester.pumpAndSettle();
    expect(_key('corsair_import_replay_error'), findsNothing);
    expect(_key('corsair_import_replay_dialog'), findsNothing);
  });
}
