import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:test/test.dart';

const _ana = StaffMemberDto(
  accountId: 'a1',
  displayName: 'Ana',
  email: 'ana@example.com',
  role: AccountRole.admin,
  status: StaffStatus.active,
);
const _unnamed = StaffMemberDto(
  accountId: 'b2',
  displayName: null,
  email: 'bor@example.com',
  role: AccountRole.member,
  status: StaffStatus.invited,
);

/// What the other side gets.
T _send<T>(Endpoint<T, Object?> endpoint, T body) => endpoint.decodeRequest(
  jsonDecode(jsonEncode(endpoint.encodeRequest(body))) as Map<String, Object?>,
);

Matcher _refuses(String field) =>
    throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

void main() {
  test('the list survives the trip', () {
    final list = StaffListDto(members: const [_ana, _unnamed], idleMinutes: 20);
    final json = jsonDecode(jsonEncode(list.toJson())) as Map<String, Object?>;
    expect(StaffListDto.fromJson(json), list);
    expect(StaffListDto.fromJson(json).hashCode, list.hashCode);
    expect(
      StaffListDto(members: const [_unnamed, _ana], idleMinutes: 20),
      isNot(list),
    );
    expect((_ana.label, _unnamed.label), ('Ana', 'bor@example.com'));
    expect(_ana.copyWith(status: .disabled), isNot(_ana));
  });

  test('a damaged person names the field', () {
    for (final (field, value) in [
      ('accountId', null),
      ('displayName', 3),
      ('role', 'waiter'),
      ('status', 'asleep'),
    ]) {
      expect(
        () => StaffMemberDto.fromJson({..._ana.toJson(), field: value}),
        _refuses(field),
      );
    }
  });

  test('requests survive the trip', () {
    final add = _send(
      addStaff,
      const AddStaffRequest(displayName: 'Ana', email: 'a@b', role: .admin),
    );
    expect(
      (add.displayName, add.email, add.role),
      ('Ana', 'a@b', AccountRole.admin),
    );
    expect(_send(inviteStaffAgain, const StaffIdRequest('a1')).accountId, 'a1');
    expect(_send(setIdleLimit, const IdleLimitRequest(45)).idleMinutes, 45);
    for (final (request, change) in const [
      (UpdateStaffRequest.rename('a1', 'Ana N.'), ('Ana N.', null, null)),
      (
        UpdateStaffRequest.setRole('a1', .member),
        (null, AccountRole.member, null),
      ),
      (
        UpdateStaffRequest.setDisabled('a1', isDisabled: false),
        (null, null, false),
      ),
    ]) {
      final sent = _send(updateStaff, request);
      expect(sent.accountId, 'a1');
      expect((sent.displayName, sent.role, sent.isDisabled), change);
    }
  });

  test('an update is one change', () {
    for (final json in [
      {'accountId': 'a1'},
      {'accountId': 'a1', 'role': 'admin', 'isDisabled': false},
    ]) {
      expect(() => UpdateStaffRequest.fromJson(json), _refuses('change'));
    }
  });

  test('an invite survives the trip and does not print its token', () {
    final invite = StaffInviteDto(
      accountId: 'a1',
      token: 'secret',
      expiresAt: DateTime.utc(2030, 1, 2, 3, 4),
    );
    final sent = StaffInviteDto.fromJson(invite.toJson());
    expect(
      (sent.accountId, sent.token, sent.expiresAt),
      ('a1', 'secret', invite.expiresAt),
    );
    expect('$invite', isNot(contains('secret')));
    expect(
      () => StaffInviteDto.fromJson({...invite.toJson(), 'expiresAt': 'soon'}),
      _refuses('expiresAt'),
    );
  });
}
