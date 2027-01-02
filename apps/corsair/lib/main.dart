import 'dart:async';

import 'package:corsair_table/corsair_table.dart' show WholeScreenScope;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_installed_app/realm_installed_app.dart';
import 'package:realm_ui/realm_ui.dart';

import 'src/app_version.dart';
import 'src/app_window.dart';
import 'src/corsair_start.dart';
import 'src/patch_notes.dart';
import 'src/updates/app_updates.dart';
import 'src/updates/open_app_updates.dart'
    if (dart.library.js_interop) 'src/updates/open_app_updates_web.dart';
import 'src/whole_screen/open_browser_screen.dart'
    if (dart.library.js_interop) 'src/whole_screen/open_browser_screen_web.dart';

/// Where the server is: at `API_BASE_URL`, where the [installed] app or the page
/// came from, or else on this computer. If there is none, the app works as
/// without a connection.
ClientEndpointConfig _resolveEndpointConfig(InstalledApp? installed) {
  const configuredApi = String.fromEnvironment('API_BASE_URL');
  final explicitOverride = configuredApi.trim().isEmpty
      ? installed?.server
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
  final installed = openInstalledApp(
    program: 'corsair',
    // The public half of the owner's key. Without it, there are no updates.
    updateKey: const String.fromEnvironment('CORSAIR_UPDATE_KEY'),
  );
  final config = _resolveEndpointConfig(installed);
  final storage = openAppStorage('corsair');
  final texts = openLongTexts('corsair', storage);
  final session = openServerSession(config, storage);
  ApiClient openApi() =>
      ApiClient(config: config, httpClient: session.openHttp());
  final (opening, _, patchNotes) = await (
    CorsairOpening.load(openApi(), storage, texts),
    loadAppVersion(rootBundle),
    AppPatchNotes.load(rootBundle, storage),
  ).wait;
  final window = AppWindow.open(storage);
  await window?.restore();
  runApp(
    AppWindowScope(
      window: window,
      child: WholeScreenScope(
        screen: window ?? openBrowserScreen(),
        child: AppUpdatesScope(
          updates: openAppUpdates(installed),
          child: AppPatchNotesScope(
            patchNotes: patchNotes,
            child: CorsairStart(
              config: config,
              storage: storage,
              texts: texts,
              session: session,
              opening: opening,
              openApi: openApi,
            ),
          ),
        ),
      ),
    ),
  );
  if (installed != null) {
    // Until then, the launcher can go back to the version before.
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
    await installed.hasStarted();
  }
}
