import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

TableDto sampleTable(String name, {String? zone, TableSpot? spot}) => TableDto(
  id: 't$name',
  name: name,
  zone: zone,
  code: TableCode(value: 'code-of-table-$name'),
  spot: spot,
);

final offline = ApiError(code: .networkError, message: 'Offline.');
