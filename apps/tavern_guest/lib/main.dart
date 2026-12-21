import 'package:material_ui/material_ui.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_menu/tavern_menu.dart';

import 'src/app.dart';

void main() {
  // The reverse proxy serves this app and the API from one origin.
  final api = ApiClient(
    config: ClientEndpointConfig.resolve(webOrigin: Uri.parse(Uri.base.origin)),
  );
  runApp(TavernGuestApp(menuRepository: ApiMenuRepository(api)));
}
