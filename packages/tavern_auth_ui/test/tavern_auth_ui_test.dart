import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

void main() {
  test('takes the name from the profile of the staff member', () async {
    const id = '7d0f9f4e-5a53-4b0a-9f0e-3a8c1b2d4e5f';
    final repository = tavernAuthRepository(
      ApiClient(
        config: ClientEndpointConfig(
          apiBaseUrl: Uri.parse('https://example.com'),
        ),
        httpClient: MockClient((request) async {
          expect(request.url.path, getMyProfile.path);
          return http.Response(
            jsonEncode(
              const StaffMemberDto(
                accountId: id,
                displayName: 'Ana',
                email: 'ana@example.com',
                role: .member,
                status: .active,
              ).toJson(),
            ),
            200,
          );
        }),
      ),
    );
    expect((await repository.myProfile()).valueOrNull, (
      accountId: id,
      name: 'Ana',
    ));
  });
}
