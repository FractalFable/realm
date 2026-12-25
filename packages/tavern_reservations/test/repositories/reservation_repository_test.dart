import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_reservations/tavern_reservations.dart';

void main() {
  test('asks for many reservations in parts, and sorts them all', () async {
    final tokens = [for (var i = 0; i < 12; i++) OrderToken.random()];
    final parts = <int>[];
    final repository = ApiReservationRepository(
      ApiClient(
        config: ClientEndpointConfig(
          apiBaseUrl: Uri.parse('https://example.com'),
        ),
        httpClient: MockClient((request) async {
          final asked = MyReservationsRequest.fromJson(
            jsonDecode(request.body) as Map<String, Object?>,
          ).tokens;
          parts.add(asked.length);
          final answer = MyReservationsDto([
            for (final token in asked)
              MyReservationDto(
                token: token,
                at: DateTime.utc(2026, 6, 30 - tokens.indexOf(token), 19),
                guests: 2,
                status: .requested,
              ),
          ]);
          return http.Response(jsonEncode(answer.toJson()), 200);
        }),
      ),
    );
    final mine = (await repository.mine(tokens)).valueOrNull!;
    expect(parts, [10, 2]);
    expect([for (final one in mine.reservations) one.token], tokens.reversed);
  });
}
