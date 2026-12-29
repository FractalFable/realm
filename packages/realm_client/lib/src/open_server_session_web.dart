import 'package:realm_core/realm_core.dart';
import 'package:web_socket/web_socket.dart';

import 'app_storage.dart';
import 'page_socket.dart';
import 'server_session.dart';

/// The session of this browser with the server named by [config].
ServerSession openServerSession(
  ClientEndpointConfig config,
  AppStorage storage,
) => const _PageSession();

class const _PageSession() extends ServerSession {
  @override
  Future<WebSocket> connect(Uri url) => PageSocket.connect(url);
}
