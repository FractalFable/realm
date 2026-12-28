import 'package:http/http.dart' as http;
import 'package:web_socket/web_socket.dart';

/// Opens an app's connections to its server, so that they all belong to the
/// person who is signed in.
///
/// This one is for a browser, which keeps the cookies and adds them itself.
class const ServerSession() {
  /// A new client for the server. Whoever asks for it closes it.
  http.Client openHttp() => http.Client();

  /// Opens a WebSocket at [url].
  Future<WebSocket> connect(Uri url) => WebSocket.connect(url);

  /// What to send along when something else gets [url], such as a picture, or
  /// `null` for nothing.
  Map<String, String>? headersFor(Uri url) => null;
}
