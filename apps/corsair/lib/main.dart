import 'package:corsair_table/corsair_table.dart' show WholeScreenScope;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'src/app_version.dart';
import 'src/app_window.dart';
import 'src/corsair_start.dart';
import 'src/updates/app_updates.dart';
import 'src/updates/open_app_updates.dart'
    if (dart.library.js_interop) 'src/updates/open_app_updates_web.dart';
import 'src/whole_screen/open_browser_screen.dart'
    if (dart.library.js_interop) 'src/whole_screen/open_browser_screen_web.dart';

/// Where the server is: at `API_BASE_URL`, or where the page came from. An app
/// that is no page looks for one on this computer. If there is none, it works
/// as without a connection.
ClientEndpointConfig _resolveEndpointConfig() {
  const configuredApi = String.fromEnvironment('API_BASE_URL');
  final explicitOverride = configuredApi.trim().isEmpty
      ? null
      : Uri.tryParse(configuredApi.trim());
  final isPage = Uri.base.isScheme('http') || Uri.base.isScheme('https');
  return ClientEndpointConfig.resolve(
    explicitOverride: explicitOverride,
    webOrigin: isPage
        ? Uri.parse(Uri.base.origin)
        : Uri(scheme: 'http', host: 'localhost', port: 8080),
  );
}

Future<void> main() async {
  SmoothTouchBinding.ensureInitialized();
  if (kIsWeb) {
    // A right click belongs to the game. Texts then show the app's own menu.
    await BrowserContextMenu.disableContextMenu();
  }
  final config = _resolveEndpointConfig();
  final storage = openAppStorage('corsair');
  final session = openServerSession(config, storage);
  ApiClient openApi() =>
      ApiClient(config: config, httpClient: session.openHttp());
  final (opening, _) = await (
    CorsairOpening.load(openApi(), storage),
    loadAppVersion(rootBundle),
  ).wait;
  final window = AppWindow.open(storage);
  await window?.restore();
  runApp(
    AppWindowScope(
      window: window,
      child: WholeScreenScope(
        screen: window ?? openBrowserScreen(),
        child: AppUpdatesScope(
          updates: openAppUpdates(),
          child: CorsairStart(
            config: config,
            storage: storage,
            session: session,
            opening: opening,
            openApi: openApi,
          ),
        ),
      ),
    ),
  );
}
