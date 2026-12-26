import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/venue_code_repository.dart';

/// Tells staff the code that guests need to order at a table, and changes it.
class VenueCodeService(
  final VenueCodeRepository _codes, {

  /// Called after every change is stored, such as to tell the staff's screens.
  final void Function()? _onChanged,
}) {
  /// The code now.
  Future<VenueCodeDto> load() => _codes.load();

  /// Makes a new code for the account [by]. The old one stops working at once.
  Future<VenueCodeDto> renew({required String by}) async {
    final code = await _codes.renew(by: by);
    _onChanged?.call();
    return code;
  }
}
