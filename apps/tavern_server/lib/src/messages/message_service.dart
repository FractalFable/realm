import 'package:tavern_core/tavern_core.dart';

import 'message_sender.dart';

/// Writes to guests through the services that the venue has a key for.
class MessageService({
  /// The venue's key for a channel, or `null` if there is none that works.
  required final Future<String?> Function(MessageChannel channel) _loadKey,

  /// The sender that a key is for, or `null` if it is for none.
  required final MessageSender? Function(MessageChannel channel, String key)
  _open,
}) {
  /// How the venue can write to guests now.
  Future<Set<MessageChannel>> channels() async => {
    for (final channel in MessageChannel.values)
      if (await _sender(channel) != null) channel,
  };

  /// Sends [message] through [channel]. Throws only a [MessageException], also if
  /// the venue no longer has a key.
  Future<void> send(MessageChannel channel, OutgoingMessage message) async {
    final MessageSender? sender;
    try {
      sender = await _sender(channel);
    } on Exception catch (e) {
      // Such as the database's.
      throw MessageException(
        null,
        'The key cannot be read: ${e.runtimeType}.',
        canRetry: true,
      );
    }
    if (sender == null) {
      throw const MessageException(null, 'There is no key for this any more.');
    }
    await sender.send(message);
  }

  Future<MessageSender?> _sender(MessageChannel channel) async =>
      switch (await _loadKey(channel)) {
        null => null,
        final key => _open(channel, key),
      };
}
