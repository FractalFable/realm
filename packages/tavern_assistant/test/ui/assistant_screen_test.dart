import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_assistant/tavern_assistant.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../samples.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_assistant_$name'));

void main() {
  late FakeAssistantRepository repository;
  setUp(() => repository = FakeAssistantRepository());

  Future<void> pump(
    WidgetTester tester, {
    bool isAdmin = false,
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = AssistantCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: AssistantScreen(isAdmin: isAdmin),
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

  Future<void> ask(WidgetTester tester, String question) async {
    await tester.enterText(_key('question_field'), question);
    await tap(tester, 'send_button');
  }

  testWidgets('says what it is for, and where questions go', (tester) async {
    await pump(tester);
    expect(find.textContaining('go to the AI service'), findsOneWidget);
    expect(find.textContaining('Nothing changes until'), findsOneWidget);
    expect(find.text('What sold best yesterday?'), findsNothing);
    await tap(tester, 'example_0');
    expect(repository.asked.single.messages.single.text, 'What is sold out?');
    expect(find.text('OK.'), findsOneWidget);
    expect(find.textContaining('go to the AI service'), findsNothing);

    await tap(tester, 'start_again_button');
    expect(find.textContaining('go to the AI service'), findsOneWidget);
    expect(_key('start_again_button'), findsNothing);
  });

  testWidgets('has an example for admins', (tester) async {
    await pump(tester, isAdmin: true);
    expect(find.text('What sold best yesterday?'), findsOneWidget);
  });

  testWidgets('keeps what is typed while it waits', (tester) async {
    final late = Completer<void>();
    repository.delay = late.future;
    await pump(tester);
    await tester.enterText(_key('question_field'), 'One');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.enterText(_key('question_field'), 'Two');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(find.text('Two'), findsOneWidget);
    late.complete();
    await tester.pumpAndSettle();
    expect(repository.asked, hasLength(1));
    await tap(tester, 'send_button');
    expect(repository.asked.last.messages.last.text, 'Two');
    expect(
      tester.widget<TextField>(_key('question_field')).controller!.text,
      isEmpty,
    );
  });

  testWidgets('makes a change only when confirmed', (tester) async {
    repository.answers.add(suggesting);
    await pump(tester);
    await ask(tester, 'Tea is out, and 2 kegs came.');
    expect(find.text('Mark as sold out: Tea'), findsOneWidget);
    expect(find.text('Add to the stock: 2 × Lager'), findsOneWidget);
    expect(repository.carriedOut, isEmpty);
    await tap(tester, 'dismiss_0_0');
    expect(find.text('Not changed'), findsOneWidget);
    await tap(tester, 'confirm_0_1');
    expect(repository.carriedOut, [delivery]);
    expect(find.text('Done'), findsOneWidget);
    expect(_key('confirm_0_0'), findsNothing);
    expect(_key('confirm_0_1'), findsNothing);
  });

  testWidgets('says when a change did not work', (tester) async {
    repository.answers.add(suggesting);
    repository.errors.addAll([gone, offline, offline]);
    await pump(tester);
    await ask(tester, 'Tea is out, and 2 kegs came.');
    await tap(tester, 'confirm_0_0');
    expect(find.textContaining('not there any more'), findsOneWidget);
    await tap(tester, 'confirm_0_1');
    expect(find.textContaining('Look at the stock before'), findsOneWidget);
    expect(_key('confirm_0_1'), findsNothing); // It could count twice.
    repository.answers.add(suggesting);
    await ask(tester, 'Again, please.');
    expect(find.textContaining('Another delivery of this'), findsOneWidget);
    expect(_key('confirm_1_1'), findsNothing);
    await tap(tester, 'confirm_0_0');
    expect(find.textContaining('You can safely try again'), findsOneWidget);
    await tap(tester, 'confirm_0_0');
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('can send whatever fits into the field', (tester) async {
    await pump(tester);
    await ask(tester, '👩‍🍳' * 600);
    final AssistantMessageDto(:text) = repository.asked.single.messages.single;
    expect(text.length, inInclusiveRange(980, maxAssistantQuestionLength));
    expect(text, endsWith('👩‍🍳'));
  });

  testWidgets('says why there is no answer', (tester) async {
    await pump(tester);
    ApiError problem(String name) => ApiError(
      code: .serviceUnavailable,
      message: 'No.',
      fieldErrors: {'assistant': name},
    );
    for (final (error, text) in [
      (offline, 'could not reach'),
      (problem('key'), 'does not accept the key'),
      (problem('limit'), 'refuses more questions'),
      (problem('request'), 'model in the settings'),
      (problem('declined'), 'does not want to answer'),
      (problem('unavailable'), 'gave no answer'),
      (ApiError(code: .rateLimited, message: 'No.'), 'Wait a minute'),
      (ApiError(code: .internalError, message: 'No.'), 'went wrong'),
    ]) {
      repository.answers.add(Err(error));
      await ask(tester, 'Hi');
      expect(find.textContaining(text), findsOneWidget);
    }
    await tap(tester, 'retry_button');
    expect(find.text('OK.'), findsOneWidget);
    expect(find.text('Hi'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    repository.answers.add(suggesting);
    await pump(tester);
    expect(find.text('Pomočnik'), findsOneWidget);
    await ask(tester, 'Čaja ni več.');
    expect(find.text('Označi kot razprodano: Čaj'), findsOneWidget);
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

      repository.answers
        ..add(suggesting)
        ..add(Err(offline));
      repository.errors.addAll([gone, offline]);
      await pump(
        tester,
        isAdmin: true,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await check();
      await ask(tester, 'Tea is out, and 2 kegs came.');
      await check();
      await tap(tester, 'confirm_0_0');
      await tap(tester, 'confirm_0_1');
      await ask(tester, 'And beer?');
      await check();
      semantics.dispose();
    });
  }
}
