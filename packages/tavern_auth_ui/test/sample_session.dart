import 'package:realm_protocol/realm_protocol.dart';

const ana = SessionDto(
  accountId: 'a1',
  email: 'ana@example.com',
  role: AccountRole.member,
  idleMinutes: 30,
);

const boss = SessionDto(
  accountId: 'b2',
  email: 'boss@example.com',
  role: AccountRole.admin,
  idleMinutes: 30,
);

final offline = ApiError(code: .networkError, message: 'Offline.');

final wrongLogin = ApiError(code: .unauthorized, message: 'Wrong.');
