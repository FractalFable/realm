import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

const _first = 'moss-lantern-owl';
const _second = 'another-river-52';

Finder _byKey(String name) => find.byKey(ValueKey('grimoire_vault_$name'));

void main() {
  late FakeVaultRepository server;
  late VaultCubit cubit;
  setUp(() => server = FakeVaultRepository());

  Future<void> open(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF283593,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    cubit = VaultCubit(server, MemoryStorage());
    addTearDown(() => unawaited(cubit.close()));
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          title: 'Example Grimoire',
          branding: AppBranding(
            name: 'Example Grimoire',
            primaryColorArgb: seed,
          ),
          brightness: brightness,
          home: VaultGate(
            builder: (context, store, _) => RealmPage(
              child: Column(
                children: [
                  const Text('My notes'),
                  RealmButton(
                    onPressed: () => showVaultKeysDialog(context),
                    child: const Text('Passphrase'),
                  ),
                  RealmButton(
                    onPressed: () =>
                        showVaultKeysDialog(context, newRecoveryKey: true),
                    child: const Text('Recovery key'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(cubit.load());
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String field, String text) =>
      tester.enterText(_byKey('${field}_field'), text);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Presses the button, and waits for the real encryption.
  Future<void> submit(WidgetTester tester) async {
    await tester.ensureVisible(_byKey('submit_button'));
    await tester.tap(_byKey('submit_button'));
    await tester.pump();
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      if (find.byType(RealmSpinner).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<String> setUpVault(WidgetTester tester) async {
    await enter(tester, 'newPassphrase', _first);
    await submit(tester);
    final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    await tap(tester, _byKey('written_down'));
    await tap(tester, _byKey('confirm_button'));
    return key;
  }

  testWidgets('goes to the notes only once the recovery key is written '
      'down', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    await open(tester);
    await enter(tester, 'newPassphrase', 'short');
    await submit(tester);
    expect(find.text('Use at least 12 characters.'), findsOneWidget);
    await enter(tester, 'newPassphrase', _first);
    await tester.pump();
    expect(find.text('Use at least 12 characters.'), findsNothing);
    await submit(tester);
    final key = (cubit.state as VaultRecoveryKeyShown).recoveryKey;
    expect(find.textContaining(key.substring(0, 9)), findsOneWidget);
    expect(find.textContaining(key.substring(30)), findsOneWidget);
    await tap(tester, _byKey('copy_button'));
    expect(copied, [key]);
    await tap(tester, _byKey('confirm_button'));
    expect(find.text('My notes'), findsNothing);
    await tap(tester, _byKey('written_down'));
    await tap(tester, _byKey('confirm_button'));
    expect(find.text('My notes'), findsOneWidget);
  });

  testWidgets('unlocks, or opens with the recovery key', (tester) async {
    await open(tester);
    final key = await setUpVault(tester);
    unawaited(cubit.lock());
    await tester.pumpAndSettle();
    expect(find.text('My notes'), findsNothing);
    await enter(tester, 'passphrase', 'wrong');
    await submit(tester);
    expect(find.textContaining('does not open your notes'), findsOneWidget);
    await tap(tester, _byKey('recover_button'));
    expect(find.textContaining('does not open your notes'), findsNothing);
    await enter(tester, 'recoveryKey', key.replaceRange(0, 1, '-'));
    await enter(tester, 'newPassphrase', _second);
    await submit(tester);
    expect(find.textContaining('Compare it'), findsOneWidget);
    await enter(tester, 'recoveryKey', key);
    await submit(tester);
    expect(find.text('My notes'), findsOneWidget);
  });

  testWidgets('changes the passphrase, and gives a new recovery key', (
    tester,
  ) async {
    await open(tester);
    final old = await setUpVault(tester);
    await tap(tester, find.text('Passphrase'));
    await enter(tester, 'passphrase', _first);
    await enter(tester, 'newPassphrase', _second);
    await submit(tester);
    expect(_byKey('keys_dialog'), findsNothing);
    expect(find.text('Your passphrase is changed.'), findsOneWidget);
    await tap(tester, find.text('Recovery key'));
    await enter(tester, 'passphrase', _first);
    await submit(tester);
    expect(find.textContaining('does not open'), findsOneWidget);
    await enter(tester, 'passphrase', _second);
    await submit(tester);
    expect(_byKey('keys_dialog'), findsNothing);
    expect(_byKey('recovery_key'), findsOneWidget);
    expect((cubit.state as VaultRecoveryKeyShown).recoveryKey, isNot(old));
  });

  testWidgets('warns if nobody knows which keys count', (tester) async {
    await open(tester);
    await setUpVault(tester);
    await tap(tester, find.text('Recovery key'));
    server.keySaveFails = .before;
    await enter(tester, 'passphrase', _first);
    await submit(tester);
    expect(find.textContaining('may have worked or not'), findsOneWidget);
    await tap(tester, _byKey('cancel_button'));
    expect(find.text('My notes'), findsOneWidget);
  });

  testWidgets('locking closes a dialog', (tester) async {
    await open(tester);
    await setUpVault(tester);
    await tap(tester, find.text('Passphrase'));
    unawaited(cubit.lock());
    await tester.pumpAndSettle();
    expect(_byKey('keys_dialog'), findsNothing);
    expect(_byKey('unlock_form'), findsOneWidget);
  });

  testWidgets('can retry when the server is gone', (tester) async {
    server.error = ApiError(code: .networkError, message: 'No.');
    await open(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    server.error = null;
    await tap(tester, _byKey('retry_button'));
    expect(find.textContaining('Choose a passphrase'), findsOneWidget);
  });

  for (final (name, brightness, seed, size) in [
    ('a light phone', Brightness.light, 0xFF283593, const Size(390, 844)),
    ('a dark phone', Brightness.dark, 0xFF2E7D32, const Size(390, 844)),
    ('a small phone', Brightness.light, 0xFF2E7D32, const Size(320, 568)),
    ('a phone sideways', Brightness.dark, 0xFF283593, const Size(844, 390)),
  ]) {
    testWidgets('fits and can be read on $name', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        for (final guideline in [
          textContrastGuideline,
          androidTapTargetGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline));
        }
      }

      await open(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await enter(tester, 'newPassphrase', _first);
      await submit(tester);
      await check();
      await tap(tester, _byKey('written_down'));
      await tap(tester, _byKey('confirm_button'));
      await tap(tester, find.text('Passphrase'));
      await check();
      unawaited(cubit.lock());
      await tester.pumpAndSettle();
      await check();
      await tap(tester, _byKey('recover_button'));
      await check();
      semantics.dispose();
    });
  }
}
