import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';

import '../sample_session.dart';

void main() {
  test('without names, the profile is whoever is signed in', () async {
    final repository = ApiAuthRepository(
      ApiClient(
        config: ClientEndpointConfig(
          apiBaseUrl: Uri.parse('https://example.com'),
        ),
        httpClient: MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/session');
          return http.Response(jsonEncode(ana.toJson()), 200);
        }),
      ),
    );
    expect((await repository.myProfile()).valueOrNull, (
      accountId: ana.accountId,
      name: null,
    ));
  });
}
