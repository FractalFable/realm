import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

const boss = StaffMemberDto(
  accountId: 'b1',
  displayName: null,
  email: 'boss@example.com',
  role: AccountRole.admin,
  status: StaffStatus.active,
);
const ana = StaffMemberDto(
  accountId: 'a1',
  displayName: 'Ana',
  email: 'ana@example.com',
  role: AccountRole.member,
  status: StaffStatus.active,
);
const bor = StaffMemberDto(
  accountId: 'c1',
  displayName: 'Bor',
  email: 'bor@example.com',
  role: AccountRole.member,
  status: StaffStatus.disabled,
);

final offline = ApiError(code: .networkError, message: 'Offline.');
final notConfirmed = ApiError(code: .forbidden, message: 'Confirm first.');
final emailTaken = ApiError(
  code: .conflict,
  message: 'Taken.',
  fieldErrors: const {'email': 'taken'},
);
