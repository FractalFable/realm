import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire/src/app.dart';
import 'package:grimoire/src/bootstrap_gate.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

Widget app(
  AppBootstrap bootstrap, {
  Brightness? brightness,
  FakeAuthRepository? auth,
  Key? key,
}) => GrimoireApp(
  key: key,
  bootstrap: bootstrap,
  authRepository: auth ?? FakeAuthRepository(),
  vaultRepository: FakeVaultRepository(),
  storage: MemoryStorage(),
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

Finder byKey(String key) => find.byKey(ValueKey(key));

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
