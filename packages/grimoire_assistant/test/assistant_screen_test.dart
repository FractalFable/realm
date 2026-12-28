import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_assistant/grimoire_assistant.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

import 'samples.dart';

Finder _key(String name) => find.byKey(ValueKey('grimoire_ai_$name'));

void main() {
  late FakeAiRepository ai;
  late TestNotes notes;
  late AssistantCubit cubit;
  late List<String> opened;

  Future<void> open(
    WidgetTester tester, {
    AiChoice? choice,
    Brightness brightness = .light,
    int seed = 0xFF283593,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    ai = FakeAiRepository(choice: choice);
    notes = TestNotes([garden, doctor, trip]);
    opened = [];
    cubit = AssistantCubit(ai, notes);
    addTearDown(cubit.close);
    await cubit.load();
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: Builder(
            builder: (context) => RealmButton(
              key: const ValueKey('open'),
              onPressed: () => unawaited(
                showAssistant(
                  context,
                  cubit: cubit,
                  notes: notes,
                  onOpenNote: opened.add,
                  pageOrigin: 'https://notes.example.com',
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String name, String text) async {
    await tester.enterText(_key(name), text);
    await tester.pumpAndSettle(); // The page scrolls to the field.
  }

  Future<void> ask(WidgetTester tester, String question) async {
    await type(tester, 'question', question);
    await tap(tester, 'send');
  }

  testWidgets('from choosing a model on this device to a note', (tester) async {
    await open(tester);
    await tap(tester, 'set_up');
    await tap(tester, 'find_models');
    expect(ai.asked.single, local.access);
    await tap(tester, 'model');
    await tap(tester, 'model_0');
    expect(find.textContaining('may read all your notes'), findsOneWidget);
    await tap(tester, 'save');

    ai.answers.addAll(const [Ok('tomatoes'), Ok('In May [1].')]);
    await ask(tester, 'When do I plant tomatoes?');
    expect(find.text('In May [1].'), findsOneWidget);
    expect(find.text('It has also read parts of:'), findsOneWidget);
    await tap(tester, 'source_0_0');
    expect(opened, hasLength(1));
    expect(_key('question'), findsNothing);

    // The conversation is still there.
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
    expect(find.text('In May [1].'), findsOneWidget);
    await tap(tester, 'start_again');
    expect(find.text('In May [1].'), findsNothing);
  });

  testWidgets('a key is asked for, hidden, and not for another service', (
    tester,
  ) async {
    await open(tester, choice: cloud);
    await tap(tester, 'settings');
    expect(find.textContaining('sk-example'), findsNothing);
    expect(find.textContaining('Leave this empty'), findsOneWidget);
    await tap(tester, 'find_models');
    expect(ai.asked.single.key, 'sk-example');

    await tap(tester, 'provider_anthropic');
    expect(_key('model'), findsNothing, reason: 'it was for OpenAI');
    await tap(tester, 'find_models');
    expect(find.text('Paste your key.'), findsOneWidget);
    await type(tester, 'key', 'my key');
    await tap(tester, 'find_models');
    expect(find.textContaining('This is not a key'), findsOneWidget);
    expect(ai.asked, hasLength(1));

    await tap(tester, 'provider_other');
    await type(tester, 'address', 'http://ai.example.com/v1');
    await tap(tester, 'find_models');
    expect(find.textContaining('has to be one with https'), findsOneWidget);
    await type(tester, 'address', 'ai.example.com/v1');
    await tap(tester, 'find_models');
    expect(ai.asked.last.key, isNull);
    expect(ai.asked.last.server, Uri.https('ai.example.com', '/v1'));

    await tap(tester, 'remove');
    expect(_key('set_up'), findsOneWidget);
    expect(ai.choice, isNull);
  });

  testWidgets('models that come late are not for another form', (tester) async {
    await open(tester);
    await tap(tester, 'set_up');
    final gate = Completer<void>();
    ai.delay = gate.future;
    await tester.tap(_key('find_models'));
    await tester.pump();
    await tester.enterText(_key('address'), 'localhost:1234/v1');
    gate.complete();
    await tester.pumpAndSettle();
    expect(_key('model'), findsNothing);
    expect(_key('find_models'), findsOneWidget);
  });

  testWidgets('says what to do if the program does not answer', (tester) async {
    await open(tester);
    await tap(tester, 'set_up');
    ai.modelsProblem = .unreachable;
    await tap(tester, 'find_models');
    expect(
      find.textContaining('OLLAMA_ORIGINS=https://notes.example.com'),
      findsOneWidget,
    );
    ai.modelsProblem = .request; // It has no list.
    await tap(tester, 'find_models');
    await type(tester, 'model', 'big-model:cloud');
    await tester.pumpAndSettle();
    expect(find.textContaining('go to the cloud behind'), findsOneWidget);
    await tap(tester, 'save');
    expect(ai.choice!.model, 'big-model:cloud');
  });

  testWidgets('people choose which notes cloud AI may read', (tester) async {
    await open(tester, choice: cloud);
    expect(find.text('OpenAI may read 0 of your 3 notes.'), findsOneWidget);
    await ask(tester, 'Tomatoes?');
    expect(_key('nothing'), findsOneWidget);
    await tap(tester, 'choose_notes');
    await tap(tester, 'read_garden');
    expect(find.text('1 of 3 on'), findsOneWidget);
    await tap(tester, 'read_all');
    expect(find.text('3 of 3 on'), findsOneWidget);
    await tap(tester, 'read_none');
    await tap(tester, 'read_trip');
    await tap(tester, 'notes_back');
    expect(find.text('OpenAI may read 1 of your 3 notes.'), findsOneWidget);
  });

  testWidgets('a wait can be cancelled, and a failure repeated', (
    tester,
  ) async {
    await open(tester, choice: local);
    final gate = Completer<void>();
    ai.delay = gate.future;
    await tester.enterText(_key('question'), 'Tomatoes?');
    await tester.tap(_key('send'));
    await tester.pump();
    expect(find.text('Looking for notes that fit…'), findsOneWidget);
    await tester.tap(_key('cancel'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RealmTextField>(_key('question')).controller!.text,
      'Tomatoes?',
    );
    gate.complete();
    await tester.pumpAndSettle();
    ai.answers.add(const Err(.limit));
    await tap(tester, 'send');
    expect(find.textContaining('reached its limit'), findsOneWidget);
    await tap(tester, 'retry');
    expect(find.textContaining('reached its limit'), findsNothing);
  });

  for (final (brightness, seed, size, textScale) in const [
    (Brightness.light, 0xFF283593, Size(390, 844), 1.0),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800), 1.0),
    (Brightness.light, 0xFF1B5E20, Size(320, 568), 1.0),
    (Brightness.dark, 0xFF283593, Size(320, 568), 2.0),
    (Brightness.light, 0xFF283593, Size(568, 320), 1.0),
    (Brightness.light, 0xFF1B5E20, Size(568, 320), 2.0),
  ]) {
    testWidgets('all of it can be used, ${brightness.name} at $size, text '
        '$textScale', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        // All of the page at once: a control that is scrolled halfway below the
        // top bar would count as too small.
        await tester.binding.setSurfaceSize(Size(size.width, 3000));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await tester.binding.setSurfaceSize(size);
        await tester.pumpAndSettle();
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      }

      await open(
        tester,
        brightness: brightness,
        seed: seed,
        size: size,
        textScale: textScale,
      );
      await check();
      await tap(tester, 'set_up');
      await tap(tester, 'provider_other');
      await type(tester, 'address', 'ai.example.com/v1');
      await tap(tester, 'find_models');
      await check();
      await tap(tester, 'model');
      await tap(tester, 'model_1');
      await tap(tester, 'save');
      await check();

      notes.notes = [
        note(
          'long',
          'A very long title about tomatoes that no small phone has room for',
          'Tomatoes in May.',
          isClosed: false,
        ),
        garden.copyWith(excludeFromCloudAi: false),
        trip,
      ];
      ai.answers.addAll(const [Ok('tomatoes'), Ok('In May [1].')]);
      await ask(tester, 'When do I plant the tomatoes in the garden?');
      ai.answers.add(const Err(.unreachable));
      await ask(tester, 'And after that?');
      await check();
      await tap(tester, 'choose_notes');
      await check();
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }
}
