import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire/src/app.dart';
import 'package:grimoire/src/bootstrap_gate.dart';
import 'package:grimoire_assistant/grimoire_assistant.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:http/http.dart' show Request, Response;
import 'package:http/testing.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

typedef AiAnswers = Future<Response> Function(Request request);

Future<Response> _noAi(Request request) => fail('nobody asked anything');

Widget app(
  AppBootstrap bootstrap, {
  Brightness? brightness,
  FakeAuthRepository? auth,
  FakeVaultRepository? vault,
  MemoryStorage? storage,
  MemoryOfflineStorage? offline,
  AiAnswers? answersAi,
  Key? key,
}) => GrimoireApp(
  key: key,
  openAi: (settings) =>
      DirectAiRepository(settings, client: MockClient(answersAi ?? _noAi)),
  bootstrap: bootstrap,
  authRepository: auth ?? FakeAuthRepository(),
  vaultRepository: vault ?? FakeVaultRepository(),
  storage: storage ?? MemoryStorage(),
  offlineStorage: offline ?? MemoryOfflineStorage(),
  brightness: brightness,
);

/// A server that keeps notes.
final keeper = AppBootstrap(
  branding: AppBranding(name: 'Example Grimoire', primaryColorArgb: 0xFF283593),
  capabilities: AppCapabilities(enabledModules: const {'grimoire', 'notes'}),
);

const ana = SessionDto(
  accountId: 'a1',
  email: 'ana@example.com',
  role: AccountRole.member,
  idleMinutes: 30,
);

Finder byKey(String key, {bool skipOffstage = true}) =>
    find.byKey(ValueKey(key), skipOffstage: skipOffstage);

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key));
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

/// Signs Ana in, sets up her notes, and opens them.
Future<void> openNotes(
  WidgetTester tester,
  FakeVaultRepository vault,
  MemoryStorage storage, {
  AppBootstrap? bootstrap,
  AiAnswers? answersAi,
}) async {
  await tester.binding.setSurfaceSize(const Size(1280, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    app(
      bootstrap ?? keeper,
      answersAi: answersAi,
      auth: FakeAuthRepository(session: ana),
      vault: vault,
      storage: storage,
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(
    byKey('grimoire_vault_newPassphrase_field'),
    'moss-lantern-owl',
  );
  await tester.tap(byKey('grimoire_vault_submit_button'));
  await tester.pump();
  expect(byKey('grimoire_gate_sign_out'), findsNothing);
  // The encryption is real, and takes real time.
  for (
    var i = 0;
    i < 100 && byKey('grimoire_vault_written_down').evaluate().isEmpty;
    i++
  ) {
    await tester.pump(const Duration(milliseconds: 60));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
  }
  await tester.pumpAndSettle();
  expect(byKey('grimoire_gate_sign_out'), findsNothing);
  await tap(tester, 'grimoire_vault_written_down');
  await tap(tester, 'grimoire_vault_confirm_button');
}

/// Gives what is saved outside of the test's clock the time it needs.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 60));
  }
  await tester.pumpAndSettle();
}

Future<void> writeNote(WidgetTester tester) async {
  await tap(tester, 'grimoire_new_note_button');
  await tester.enterText(byKey('grimoire_new_note_title'), 'Herbs');
  await tap(tester, 'grimoire_new_note_submit');
  await settle(tester);
}

void main() {
  testWidgets('a server that keeps notes asks who it is, and then for the '
      'passphrase', (tester) async {
    await tester.pumpWidget(app(keeper));
    await tester.pumpAndSettle();
    expect(find.text('Example Grimoire'), findsOneWidget);
    expect(byKey('auth_email_field'), findsOneWidget);
    expect(byKey('grimoire_scaffold'), findsNothing);
    expect(byKey('grimoire_demo_banner'), findsNothing);

    final auth = FakeAuthRepository(session: ana);
    await tester.pumpWidget(app(keeper, auth: auth, key: UniqueKey()));
    await tester.pumpAndSettle();
    expect(find.text('Choose a passphrase for your notes'), findsOneWidget);
    expect(byKey('grimoire_scaffold'), findsNothing);
  });

  testWidgets('whoever is next can sign in although the notes are locked', (
    tester,
  ) async {
    await openNotes(tester, FakeVaultRepository(), MemoryStorage());
    await tap(tester, 'grimoire_lock_button');
    await settle(tester);
    expect(find.text('Unlock your notes'), findsOneWidget);
    await tap(tester, 'grimoire_gate_sign_out');
    expect(byKey('auth_email_field'), findsOneWidget);
  });

  testWidgets('answers from a note, and keeps the key locked with the notes', (
    tester,
  ) async {
    final storage = MemoryStorage();
    final keys = <String?>[];
    await openNotes(
      tester,
      FakeVaultRepository(),
      storage,
      bootstrap: AppBootstrap(
        branding: keeper.branding,
        capabilities: AppCapabilities(
          aiAssistantEnabled: true,
          enabledModules: const {'grimoire', 'notes'},
        ),
      ),
      answersAi: (request) async {
        keys.add(request.headers['authorization']);
        return Response(
          jsonEncode(
            request.url.path.endsWith('/models')
                ? {
                    'data': [
                      {'id': 'example-chat'},
                    ],
                  }
                : {
                    'choices': [
                      {
                        'finish_reason': 'stop',
                        'message': {'role': 'assistant', 'content': 'Yes [1].'},
                      },
                    ],
                  },
          ),
          200,
        );
      },
    );
    await writeNote(tester);
    expect(byKey('grimoire_ask_button'), findsOneWidget);
    await tap(tester, 'grimoire_ask_button');
    await tap(tester, 'grimoire_ai_set_up');
    await tap(tester, 'grimoire_ai_provider_openAi');
    await tester.enterText(byKey('grimoire_ai_key'), 'sk-example');
    await tester.pumpAndSettle();
    await tap(tester, 'grimoire_ai_find_models');
    await tap(tester, 'grimoire_ai_save');
    await settle(tester);
    expect(byKey('grimoire_ai_temporary'), findsNothing);
    expect(storage.texts.toString(), isNot(contains('sk-example')));

    // A new note is closed to cloud AI.
    Future<void> ask() async {
      await tester.enterText(byKey('grimoire_ai_question'), 'Any herbs?');
      await tap(tester, 'grimoire_ai_send');
      await settle(tester);
    }

    await ask();
    expect(byKey('grimoire_ai_nothing'), findsOneWidget);
    await tap(tester, 'grimoire_ai_choose_notes');
    await tap(tester, 'grimoire_ai_read_all');
    await tap(tester, 'grimoire_ai_notes_back');
    await ask();
    expect(find.text('Yes [1].'), findsOneWidget);
    expect(keys, List.filled(3, 'Bearer sk-example'));

    // Whatever locks the notes also takes the conversation from the screen.
    final vault = tester
        .element(byKey('grimoire_scaffold', skipOffstage: false))
        .read<VaultCubit>();
    unawaited(vault.lock());
    await settle(tester);
    expect(find.text('Unlock your notes'), findsOneWidget);
    expect(find.text('Yes [1].'), findsNothing);
  });

  testWidgets('asks before text is lost that is stored nowhere', (
    tester,
  ) async {
    final vault = FakeVaultRepository();
    final storage = MemoryStorage();
    await openNotes(tester, vault, storage);
    storage.room = 0;
    vault.savesFail = true;
    await writeNote(tester);

    await tester.tap(byKey('grimoire_lock_button'));
    await settle(tester);
    expect(find.text('Some text is not saved'), findsOneWidget);
    await tap(tester, 'grimoire_stay');
    expect(find.text('Herbs'), findsWidgets);

    await tap(tester, 'grimoire_account_menu');
    await tester.tap(byKey('grimoire_sign_out'));
    await settle(tester);
    expect(find.text('Some text is not saved'), findsOneWidget);
    expect(find.text('Herbs'), findsWidgets);
    await tap(tester, 'grimoire_leave_anyway');
    await settle(tester);
    expect(byKey('auth_email_field'), findsOneWidget);
  });

  testWidgets('locks without a question once this device has the text', (
    tester,
  ) async {
    final vault = FakeVaultRepository();
    await openNotes(tester, vault, MemoryStorage());
    vault.savesFail = true;
    await writeNote(tester);
    await tester.tap(byKey('grimoire_lock_button'));
    await settle(tester);
    expect(find.text('Unlock your notes'), findsOneWidget);
  });

  testWidgets('says that it still saves, and leaves only once', (tester) async {
    final vault = FakeVaultRepository();
    await openNotes(tester, vault, MemoryStorage());
    await writeNote(tester);
    final answer = Completer<void>();
    vault.delay = answer.future;
    await tester.enterText(find.byType(EditableText).last, 'Thyme');
    await tester.tap(byKey('grimoire_lock_button'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Saving your notes first'), findsOneWidget);
    await tester.tap(byKey('grimoire_lock_button'));
    await tester.pump();
    expect(find.text('Unlock your notes'), findsNothing);
    answer.complete();
    await settle(tester);
    expect(find.text('Unlock your notes'), findsOneWidget);
    expect(find.textContaining('Saving your notes first'), findsNothing);
  });

  testWidgets('the link for the first account opens its form', (tester) async {
    tester.platformDispatcher.defaultRouteNameTestValue = '/setup/token';
    addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    final auth = FakeAuthRepository();
    await tester.pumpWidget(app(keeper, auth: auth));
    await tester.pumpAndSettle();
    expect(byKey('auth_newPassword_field'), findsOneWidget);
    auth.session = ana;
    await tester.enterText(byKey('auth_email_field'), 'ana@example.com');
    await tester.enterText(
      byKey('auth_newPassword_field'),
      'seven calm harbors',
    );
    await tester.tap(byKey('auth_submit_button'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a passphrase for your notes'), findsOneWidget);
  });

  testWidgets('a server without a database shows a demo and says so', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        AppBootstrap(
          branding: keeper.branding,
          capabilities: AppCapabilities(enabledModules: const {'grimoire'}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(byKey('grimoire_demo_banner'), findsOneWidget);
    expect(find.text('Vault Architecture'), findsOneWidget);
    expect(byKey('grimoire_lock_button'), findsNothing);
    expect(byKey('grimoire_account_menu'), findsNothing);
  });

  testWidgets('says that the server cannot be reached, and tries again', (
    tester,
  ) async {
    var isUp = false;
    final storage = MemoryStorage();
    final api = ApiClient(
      config: ClientEndpointConfig.resolve(
        webOrigin: Uri.parse('https://example.com'),
      ),
      httpClient: MockClient(
        (request) async => isUp
            ? Response(jsonEncode(keeper.toJson()), 200)
            : Response('', 502),
      ),
    );
    await tester.pumpWidget(
      BootstrapGate(
        api: api,
        storage: storage,
        builder: (bootstrap) =>
            Text(bootstrap.branding.name, textDirection: .ltr),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('We could not reach the server.'), findsOneWidget);
    isUp = true;
    await tester.tap(byKey('grimoire_start_retry_button'));
    await tester.pumpAndSettle();
    expect(find.text('Example Grimoire'), findsOneWidget);

    // From now on, this device knows the answer.
    isUp = false;
    await tester.pumpWidget(
      BootstrapGate(
        key: UniqueKey(),
        api: api,
        storage: storage,
        builder: (bootstrap) =>
            Text(bootstrap.branding.name, textDirection: .ltr),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Example Grimoire'), findsOneWidget);
  });

  testWidgets('without a connection, the notes are only locked, also after a '
      'while without use', (tester) async {
    final auth = FakeAuthRepository(session: ana);
    final vault = FakeVaultRepository();
    final storage = MemoryStorage();
    final offline = MemoryOfflineStorage();
    Widget start() => app(
      keeper,
      auth: auth,
      vault: vault,
      storage: storage,
      offline: offline,
      key: UniqueKey(),
    );
    vault.keys = (await tester.runAsync(
      () => VaultKey.create('moss-lantern-owl'),
    ))!.keys;
    await tester.pumpWidget(start());
    await tester.pumpAndSettle();
    expect(find.text('Enter the passphrase of your notes.'), findsOneWidget);

    ApiError lost() => ApiError(code: .networkError, message: 'No.');
    vault.error = lost();
    auth.errors['resume'] = [lost(), lost()];
    await tester.pumpWidget(start());
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection.'), findsOneWidget);
    expect(byKey('auth_email_field'), findsNothing);

    auth.errors['currentSession'] = [
      ApiError(code: .unauthorized, message: 'Your session has ended.'),
      lost(),
    ];
    await tester
        .element(byKey('grimoire_vault_unlock_form'))
        .read<SessionCubit>()
        .refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection.'), findsOneWidget);
    expect(byKey('auth_email_field'), findsNothing);
  });

  testWidgets('renders light and dark themes with two AppBranding seeds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final first = AppBootstrap(
      branding: AppBranding(
        name: 'Example Grimoire',
        primaryColorArgb: 0xFF283593,
      ),
      capabilities: AppCapabilities(
        aiAssistantEnabled: true,
        enabledModules: const {'grimoire'},
      ),
    );
    final second = AppBootstrap(
      branding: AppBranding(
        name: 'Second Grimoire',
        primaryColorArgb: 0xFF1B5E20,
      ),
    );

    await tester.pumpWidget(app(first, brightness: .light));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('grimoire_scaffold')), findsOneWidget);
    expect(find.text('Example Grimoire'), findsOneWidget);
    expect(find.text('Local RAG A2UI Surface Ready'), findsOneWidget);
    final lightScheme = RealmStyle.of(
      tester.element(find.byKey(const ValueKey('grimoire_scaffold'))),
    );
    expect(lightScheme.brightness, Brightness.light);

    await tester.pumpWidget(
      app(second, brightness: .dark, key: const ValueKey(2)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Second Grimoire'), findsOneWidget);
    expect(find.byKey(const ValueKey('realm_a2ui_disabled_card')), findsOne);
    final darkScheme = RealmStyle.of(
      tester.element(find.byKey(const ValueKey('grimoire_scaffold'))),
    );
    expect(darkScheme.brightness, Brightness.dark);
    expect(darkScheme.colors.brand, isNot(equals(lightScheme.colors.brand)));
  });

  testWidgets(
    'supports compact/expanded viewports, note switching, scripts, and a11y',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          app(
            AppBootstrap(
              branding: AppBranding(
                name: 'Example Grimoire',
                primaryColorArgb: 0xFF283593,
              ),
              capabilities: AppCapabilities(
                aiAssistantEnabled: true,
                enabledModules: const {'grimoire'},
              ),
            ),
            brightness: .light,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('grimoire_note_vault-overview')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Backlinks: 1'), findsOneWidget);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('grimoire_script_run_b4')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('realm_a2ui_surface_script_b4')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('grimoire_note_script-playground')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('grimoire_active_note_title')),
          findsOneWidget,
        );
        expect(find.text('Backlinks: 1'), findsOneWidget);
      } finally {
        await tester.binding.setSurfaceSize(null);
        semantics.dispose();
      }
    },
  );
}
