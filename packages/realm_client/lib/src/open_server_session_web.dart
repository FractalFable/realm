import 'package:realm_core/realm_core.dart';

import 'app_storage.dart';
import 'server_session.dart';

/// The session of this browser with the server named by [config].
ServerSession openServerSession(
  ClientEndpointConfig config,
  AppStorage storage,
) => const ServerSession();
