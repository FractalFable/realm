import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_integrations/tavern_integrations.dart';

import '../samples.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_integrations_$name'));

void main() {
  late FakeIntegrationRepository repository;
  late int refusals;
  setUp(() {
    refusals = 0;
    repository = FakeIntegrationRepository([saved, fixed, unreadable]);
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = IntegrationsCubit(repository, onRefused: () => refusals++);
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      RealmApp(
        title: 'Example Realm',
        branding: AppBranding(name: 'Example Venue', primaryColorArgb: seed),
        brightness: brightness,
        home: RealmPage(
          child: BlocProvider.value(
            value: cubit,
            child: const IntegrationsScreen(),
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

  EditableText field(WidgetTester tester) => tester.widget(
    find.descendant(
      of: _key('api_key_field'),
      matching: find.byType(EditableText),
    ),
  );

  testWidgets('says which services have a key', (tester) async {
    await pump(tester);
    expect(find.text('No key'), findsNWidgets(2));
    expect(find.text('Saved on 2029-05-06\nEnds in a1b2'), findsOneWidget);
    expect(find.textContaining('can only be changed there'), findsOneWidget);
    expect(find.textContaining('Enter it again.'), findsOneWidget);
    expect(_key('edit_email'), findsNothing); // Set by the operator.
    expect(_key('delete_email'), findsNothing);
    expect(_key('delete_aiLlm'), findsNothing); // Nothing to delete.
    expect(_key('warning'), findsNothing);
  });

  testWidgets('adds a key, hidden unless asked', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_aiLlm');
    await tester.enterText(_key('model_field'), 'example');
    expect(find.text('Add key: AI assistant'), findsOneWidget);
    expect(field(tester).obscureText, isTrue);
    await tester.enterText(_key('api_key_field'), 'a b');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('Paste the whole key'), findsOneWidget);
    await tester.enterText(_key('api_key_field'), ' example-key-012345 ');
    await tap(tester, 'show_button');
    expect(field(tester).obscureText, isFalse);
    await tester.tapAt(const Offset(5, 5)); // Must not lose what was pasted.
    await tester.pumpAndSettle();
    await tap(tester, 'confirm_button');
    expect(_key('dialog'), findsNothing);
    expect(repository.lastKey, 'anthropic:example:example-key-012345');
    expect(find.text('Saved on 2030-01-02\nEnds in 2345'), findsOneWidget);
    expect(find.textContaining('example-key'), findsNothing);
  });

  testWidgets('warns before it replaces a key that works', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_payments');
    expect(find.textContaining('is lost'), findsOneWidget);
    await tap(tester, 'cancel_button');
    await tap(tester, 'edit_sms');
    expect(find.textContaining('is lost'), findsNothing);
    await tap(tester, 'service_brevo');
    await tester.enterText(_key('sender_field'), 'Example');
    await tester.enterText(_key('country_code_field'), '386');
    await tester.enterText(_key('api_key_field'), 'new-key');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('Enter it again.'), findsNothing);
    expect(repository.lastKey, 'brevo:Example:386:new-key');
  });

  testWidgets('keeps the key in the dialog if saving fails', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_aiLlm');
    await tester.enterText(_key('model_field'), 'example');
    await tester.enterText(_key('api_key_field'), 'new-key');
    repository.errors.add(offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    expect(field(tester).controller.text, 'new-key');
    await tap(tester, 'confirm_button');
    expect(_key('dialog'), findsNothing);
    expect(repository.lastKey, 'anthropic:example:new-key');
  });

  testWidgets('asks for every part of a payment key', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_payments');
    await tap(tester, 'confirm_button');
    expect(find.text('This is missing.'), findsNWidgets(3));
    bool isHidden(String name) => tester
        .widget<EditableText>(
          find.descendant(of: _key(name), matching: find.byType(EditableText)),
        )
        .obscureText;
    expect(isHidden('client_id_field'), isFalse);
    expect(isHidden('payment_key_field'), isTrue);
    expect(isHidden('api_key_field'), isTrue);
    await tap(tester, 'show_button');
    expect(isHidden('payment_key_field'), isFalse);
    await tester.enterText(_key('client_id_field'), ' 42 ');
    await tester.enterText(_key('api_key_field'), 'example-key');
    for (final damaged in ['a b', 'a\u200Bb']) {
      await tester.enterText(_key('payment_key_field'), damaged);
      await tap(tester, 'confirm_button');
      expect(find.textContaining('Paste the whole key'), findsOneWidget);
    }
    expect(repository.lastKey, isNull);
    await tester.enterText(_key('payment_key_field'), 'a:b');
    repository.errors.add(offline);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(repository.lastKey, 'besteron:42:a%3Ab:example-key');

    await tap(tester, 'edit_payments');
    await tester.enterText(_key('client_id_field'), '42');
    await tester.enterText(_key('payment_key_field'), 'a');
    await tester.enterText(_key('api_key_field'), 'b');
    await tap(tester, 'test_switch');
    await tap(tester, 'confirm_button');
    expect(repository.lastKey, 'besteron-test:42:a:b');
  });

  testWidgets('asks for everything that the till needs', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_posFiscal');
    expect(_key('test_switch'), findsNothing);
    for (final (field, text) in [
      ('server', 'till.example.com'),
      ('business_id', '7'),
      ('client_id', 'c'),
      ('client_secret', 's:1'),
    ]) {
      await tester.enterText(_key('${field}_field'), text);
    }
    await tap(tester, 'confirm_button');
    expect(repository.lastKey, 'eblagajna:till.example.com:7:c:s%3A1');
  });

  testWidgets('asks which service has the language model', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_payments');
    expect(_key('service_button'), findsNothing); // Only one can do it.
    await tap(tester, 'cancel_button');

    await tap(tester, 'edit_aiLlm');
    await tester.enterText(_key('api_key_field'), 'for-the-first');
    await tap(tester, 'confirm_button');
    expect(find.text('This is missing.'), findsOneWidget);
    await tap(tester, 'service_openai');
    expect(find.text('This is missing.'), findsNothing);
    expect(find.textContaining('with the same API'), findsOneWidget);
    expect(field(tester).controller.text, isEmpty); // Not for this service.
    await tester.enterText(_key('model_field'), 'example/model');
    await tester.enterText(_key('api_key_field'), 'new-key');
    for (final wrong in [
      'http://api.example.com/v1',
      'http://127.0.0.1.example.com',
      'api.example.com/v1?a=b',
      'me@api.example.com',
    ]) {
      await tester.enterText(_key('server_field'), wrong);
      await tap(tester, 'confirm_button');
      expect(find.textContaining('Enter an address such'), findsOneWidget);
    }
    expect(repository.lastKey, isNull);
    await tester.enterText(_key('server_field'), 'HTTPS://API.example.com');
    await tester.enterText(_key('model_field'), 'example model');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('Enter an address such'), findsNothing);
    expect(find.textContaining('Enter this without spaces'), findsOneWidget);
    await tester.enterText(_key('model_field'), 'example/model');
    await tester.enterText(_key('server_field'), ' api.example.com/v1 ');
    await tap(tester, 'confirm_button');
    expect(
      repository.lastKey,
      'openai:api.example.com%2Fv1:example%2Fmodel:new-key',
    );
  });

  testWidgets('asks who sends emails', (tester) async {
    repository = FakeIntegrationRepository([]);
    await pump(tester);
    await tap(tester, 'edit_email');
    expect(find.textContaining('domain is yours'), findsOneWidget);
    await tester.enterText(_key('sender_field'), 'Example Venue');
    await tester.enterText(_key('api_key_field'), 'new-key');
    await tap(tester, 'confirm_button');
    expect(find.text('Enter an email address.'), findsOneWidget);
    await tester.enterText(_key('sender_field'), 'example.com');
    await tap(tester, 'confirm_button');
    expect(find.text('Enter an email address.'), findsOneWidget);
    await tester.enterText(_key('sender_field'), 'venue@example.com');
    await tap(tester, 'confirm_button');
    expect(repository.lastKey, 'resend:venue%40example.com:new-key');

    await tap(tester, 'edit_email');
    await tap(tester, 'service_brevo');
    await tester.enterText(_key('sender_field'), 'venue@example.com');
    await tester.enterText(_key('api_key_field'), 'other-key');
    await tap(tester, 'confirm_button');
    expect(repository.lastKey, 'brevo:venue%40example.com:other-key');
  });

  testWidgets('asks who sends text messages', (tester) async {
    repository = FakeIntegrationRepository([]);
    await pump(tester);
    await tap(tester, 'edit_sms');
    expect(find.textContaining('costs money'), findsOneWidget);
    await tester.enterText(_key('sender_field'), 'TwelveLetter');
    await tester.enterText(_key('country_code_field'), 'SI');
    await tester.enterText(_key('account_sid_field'), 'SK${'a' * 32}');
    await tester.enterText(_key('auth_token_field'), 'secret');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('Enter up to 11 letters'), findsOneWidget);
    expect(find.textContaining('up to three digits'), findsOneWidget);
    expect(find.textContaining('start with AC'), findsOneWidget);
    expect(repository.lastKey, isNull);
    await tester.enterText(_key('sender_field'), '+15550100123');
    await tester.enterText(_key('country_code_field'), '+386');
    await tester.enterText(_key('account_sid_field'), 'AC${'a' * 32}');
    await tap(tester, 'confirm_button');
    expect(
      repository.lastKey,
      'twilio:%2B15550100123:%2B386:AC${'a' * 32}:secret',
    );

    await tap(tester, 'edit_sms');
    await tap(tester, 'service_brevo');
    await tester.enterText(_key('sender_field'), 'My Pub');
    await tester.enterText(_key('country_code_field'), '386');
    await tester.enterText(_key('api_key_field'), 'new-key');
    await tap(tester, 'confirm_button');
    expect(repository.lastKey, 'brevo:My%20Pub:386:new-key');
  });

  testWidgets('sends once, and stays open meanwhile', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_aiLlm');
    await tester.enterText(_key('model_field'), 'example');
    await tester.enterText(_key('api_key_field'), 'new-key');
    final late = Completer<void>();
    repository
      ..delay = late.future
      ..errors.add(offline); // For a second call, it would be used up.
    await tester.tap(_key('confirm_button'));
    await tester.tap(_key('confirm_button')); // Before the next frame.
    await tester.pump();
    await tester.tap(_key('cancel_button'));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(_key('dialog'), findsOneWidget);
    late.complete();
    await tester.pumpAndSettle();
    expect(repository.lastKey, isNull);
    expect(find.textContaining('could not reach'), findsOneWidget);
  });

  testWidgets('deletes a key after asking', (tester) async {
    await pump(tester);
    await tap(tester, 'delete_payments');
    await tap(tester, 'cancel_button');
    expect(find.textContaining('a1b2'), findsOneWidget);
    await tap(tester, 'delete_payments');
    expect(find.text('Delete key: Online payments'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(find.textContaining('a1b2'), findsNothing);
    expect(_key('delete_payments'), findsNothing);
  });

  testWidgets('closes the dialog when the session has ended', (tester) async {
    await pump(tester);
    await tap(tester, 'delete_payments');
    repository.errors.add(notConfirmed);
    await tap(tester, 'confirm_button');
    expect(_key('dialog'), findsNothing);
    expect(refusals, 1);
  });

  testWidgets('without a master key, keys can only be deleted', (tester) async {
    repository.canSave = false;
    await pump(tester);
    expect(_key('warning'), findsOneWidget);
    expect(
      tester.widget<RealmIconButton>(_key('edit_aiLlm')).onPressed,
      isNull,
    );
    await tap(tester, 'delete_payments');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('a1b2'), findsNothing);
  });

  testWidgets('explains what the server refuses', (tester) async {
    await pump(tester);
    await tap(tester, 'edit_aiLlm');
    await tester.enterText(_key('model_field'), 'example');
    await tester.enterText(_key('api_key_field'), 'new-key');
    for (final (code, field, text) in [
      (ApiErrorCode.conflict, 'masterKey', 'REALM_MASTER_KEY'),
      (ApiErrorCode.conflict, 'provider', 'changed meanwhile'),
      (ApiErrorCode.validationFailed, 'key', 'Paste the whole key'),
      (ApiErrorCode.internalError, 'x', 'Something went wrong'),
    ]) {
      repository.errors.add(
        ApiError(code: code, message: 'No.', fieldErrors: {field: 'no'}),
      );
      await tap(tester, 'confirm_button');
      expect(find.textContaining(text), findsOneWidget);
    }
  });

  testWidgets('can retry', (tester) async {
    repository.errors.add(offline);
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('Online payments'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Ključi API'), findsOneWidget);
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

      repository.canSave = false;
      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await tap(tester, 'delete_payments');
      await check();
      await tap(tester, 'cancel_button');
      repository.canSave = true;
      await tap(tester, 'delete_sms');
      await tap(tester, 'confirm_button'); // Fetches the list again.
      for (final dialog in ['edit_payments', 'edit_aiLlm']) {
        await tap(tester, dialog);
        await tap(tester, 'confirm_button'); // Shows the error.
        await check();
        await tap(tester, 'cancel_button');
      }
      semantics.dispose();
    });
  }
}
