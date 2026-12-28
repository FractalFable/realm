import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient, stderr;

import 'package:realm_auth/realm_auth.dart' show CurrentSession, sessionEnded;
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart' show RateLimiter;
import 'package:realm_vault/realm_vault.dart';
import 'package:realm_web_push/realm_web_push.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/push_repository.dart';

/// What staff get a notification about. The name goes to the browser.
enum StaffNotice {
  /// A guest has ordered, or a staff member has for them.
  order,

  /// A guest has ordered something to take away.
  takeaway,

  /// A guest asks for a table on some day.
  reservation,

  /// A guest wants somebody to come.
  waiter,

  /// A guest wants to pay.
  bill,

  /// The time for a checklist is over, and it is not done.
  checklist,
}

typedef _Sender = ({SenderKey key, WebPushClient client});

/// Notifies the staff's phones and tablets, also while the app is closed, and
/// delivers what others have to say.
///
/// Whoever holds a locked phone can read a notification. So it says only what
/// happened and at which table: never what was ordered, a price, or a name. For
/// takeaway and reservations, there is only a name, so it says nothing but that.
class PushService(
  final PushRepository _browsers, {

  /// Encrypts the server's key. Without it there are no notifications.
  required final KeyVault? _vault,

  /// The id of the venue, which the encrypted key is bound to.
  required final Future<String> Function() _venueId,

  /// Where this server is, so that a push service can tell whose it is. They
  /// want to know, and browsers need HTTPS, so without such an address there are
  /// no notifications either.
  required final Uri? _publicUrl,
  final HttpClient? _http,

  /// Told what came out of each notification, which push service it went to, and
  /// when it went out.
  final void Function(PushOutcome outcome, String host, DateTime sentAt)?
  _onOutcome,
  final Duration _retryAfter = defaultRetryAfter,
  final DateTime Function() _clock = DateTime.now,
}) {
  /// How long a push service keeps a notification for a phone that is offline.
  /// After that, somebody else has long been at the table.
  static const life = Duration(minutes: 5);

  /// How long a push service gets to recover before the second try.
  static const defaultRetryAfter = Duration(seconds: 5);

  /// A venue does not get more than this in a minute, but somebody who plays
  /// with a table's code might. The board still shows everything.
  final RateLimiter _limiter = RateLimiter(maxRequests: 60);
  Future<_Sender?>? _sender;

  /// The key that a browser needs to subscribe. The first call makes the key,
  /// and encrypts it with the newest master key.
  Future<PushKeyDto> key() async =>
      PushKeyDto((await _loadSender())?.key.publicKey);

  /// Notifies the browser of this session from now on.
  Future<ApiResult<void>> subscribe(
    CurrentSession current,
    PushSubscriptionDto browser,
  ) async {
    if (!accepts(browser)) {
      return Err(invalidBrowser);
    }
    return await _browsers.save(current.idHash, browser)
        ? const Ok(null)
        : Err(sessionEnded);
  }

  /// Stops notifying the browser of this session.
  Future<void> unsubscribe(CurrentSession current) =>
      _browsers.delete(current.idHash);

  /// Tells every browser that something happened, at [table] if it was at one,
  /// or with these [checklists].
  /// Call it after that is stored, and do not wait for it: this can take a
  /// while, and never fails.
  ///
  /// Leaves out the browser of the session [except], whose user did it.
  Future<void> notify(
    StaffNotice notice, {
    GuestTableDto? table,
    List<String> checklists = const [],
    CurrentSession? except,
  }) => _guarded(() async {
    if (await _loadSender() == null) {
      return;
    }
    final browsers = await _browsers.all(_clock(), except: except?.idHash);
    if (browsers.isEmpty || !_limiter.allowKey('all')) {
      return;
    }
    final text = jsonEncode({
      'notice': notice.name,
      if (table != null && !table.isTakeaway) ...{
        'table': table.name,
        'zone': table.zone,
      },
      // A message has room for about 4,000 bytes.
      if (checklists.isNotEmpty) 'checklists': checklists.take(10).join(', '),
    });
    await deliver(text, to: browsers, life: life, forget: _browsers.forget);
  });

  /// Whether [browser] is one that this server can send something to.
  static bool accepts(PushSubscriptionDto browser) => _parse(browser) != null;

  /// Sends [text] to each browser in [to], and calls [forget] with the address
  /// of one that is gone. A push service keeps it for [life] if a phone is
  /// offline. After an error it tries once more, unless [isCurrent] says by then
  /// that the news is old. This can take a while, and never fails.
  Future<void> deliver(
    String text, {
    required List<PushSubscriptionDto> to,
    required Duration life,
    required Future<void> Function(String endpoint) forget,
    Future<bool> Function()? isCurrent,
  }) => _guarded(() async {
    final client = (await _loadSender())?.client;
    if (client == null) {
      return;
    }
    final sending = <Future<void>>[];
    for (final browser in to) {
      // Each on its own, so that one failure stops nobody else's.
      sending.add(
        _guarded(() => _send(client, browser, text, life, forget, isCurrent)),
      );
      // Encrypting takes a while. Requests can go in between.
      await Future<void>.delayed(.zero);
    }
    await sending.wait;
  });

  static Future<void> _guarded(Future<void> Function() run) async {
    try {
      await run();
    } on Object catch (e) {
      // What it is about is stored, and the apps show it.
      stderr.writeln('Could not send a notification: ${e.runtimeType}');
    }
  }

  Future<void> _send(
    WebPushClient client,
    PushSubscriptionDto browser,
    String text,
    Duration life,
    Future<void> Function(String endpoint) forget,
    Future<bool> Function()? isCurrent,
  ) async {
    final subscription = _parse(browser);
    if (subscription == null) {
      return await forget(browser.endpoint);
    }
    var sentAt = _clock();
    var outcome = await client.send(subscription, text, life: life);
    if (outcome == .unavailable) {
      await Future<void>.delayed(_retryAfter);
      if (await isCurrent?.call() ?? true) {
        sentAt = _clock();
        outcome = await client.send(subscription, text, life: life);
      }
    }
    _onOutcome?.call(outcome, subscription.endpoint.host, sentAt);
    if (outcome == .gone) {
      await forget(browser.endpoint);
    } else if (outcome != .sent) {
      stderr.writeln(
        'No notification through ${subscription.endpoint.host}: '
        '${outcome.name}.',
      );
    }
  }

  static PushSubscription? _parse(PushSubscriptionDto browser) => .tryParse(
    endpoint: browser.endpoint,
    p256dh: browser.p256dh,
    auth: browser.auth,
  );

  Future<_Sender?> _loadSender() async {
    final loading = _sender ??= _openSender();
    try {
      return await loading;
    } on Object {
      // The database may be back next time.
      if (identical(_sender, loading)) {
        _sender = null;
      }
      rethrow;
    }
  }

  Future<_Sender?> _openSender() async {
    final vault = _vault;
    final contact = _publicUrl;
    if (vault == null || contact == null || !contact.isScheme('https')) {
      return null;
    }
    final label = SecretLabel(owner: await _venueId(), provider: 'webPush');
    // Another server on the same database may change it at the same time.
    for (var tries = 0; tries < 5; tries++) {
      final saved = await _browsers.senderKey();
      if (saved == null) {
        await _browsers.addSenderKey(
          await vault.seal(label, SenderKey.generate().secret),
        );
        continue;
      }
      try {
        if (vault.needsRewrap(saved)) {
          await _browsers.replaceSenderKey(
            await vault.rewrap(label, saved),
            old: saved,
            isOther: false,
          );
          continue;
        }
        final key = SenderKey.parse(await vault.open(label, saved));
        final client = WebPushClient(
          key: key,
          contact: contact,
          http: _http,
          clock: _clock,
        );
        return (key: key, client: client);
      } on VaultException {
        // The master key is gone, and with it this key. Browsers subscribe
        // again by themselves when somebody opens the app.
        await _browsers.replaceSenderKey(
          await vault.seal(label, SenderKey.generate().secret),
          old: saved,
          isOther: true,
        );
      }
    }
    throw StateError('The key for notifications keeps changing.');
  }

  /// Closes all connections.
  Future<void> close() async {
    try {
      (await _sender)?.client.close();
    } on Object {
      // It never opened.
    }
  }
}

/// The answer to a browser that this server sends nothing to.
final invalidBrowser = ApiError(
  code: .validationFailed,
  message: 'This browser cannot get notifications from here.',
  fieldErrors: const {'endpoint': 'invalid'},
);
