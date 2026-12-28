import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

final class _FakeSender implements MessageSender {
  final List<String> sent = [];

  @override
  Future<void> send(OutgoingMessage message) async => sent.add(message.to);
}

void main() {
  const message = OutgoingMessage(
    id: '1',
    to: 'guest@example.com',
    fromName: '',
    subject: '',
    text: '',
  );

  test('uses the channels with a good key, as it is now', () async {
    final sender = _FakeSender();
    final keys = {MessageChannel.email: 'good', MessageChannel.sms: 'bad'};
    final messages = MessageService(
      loadKey: (channel) async => keys[channel],
      open: (_, key) => key == 'good' ? sender : null,
    );
    expect(await messages.channels(), {MessageChannel.email});
    await messages.send(.email, message);
    expect(sender.sent, ['guest@example.com']);

    keys.clear();
    expect(await messages.channels(), isEmpty);
    await expectLater(
      messages.send(.email, message),
      throwsA(
        isA<MessageException>()
            .having((e) => e.problem, 'problem', isNull)
            .having((e) => e.canRetry, 'canRetry', isFalse),
      ),
    );
    expect(sender.sent, hasLength(1));
  });

  test('can try again if the database does not answer', () async {
    final messages = MessageService(
      loadKey: (_) async => throw const FormatException('secret'),
      open: (_, _) => _FakeSender(),
    );
    await expectLater(
      messages.send(.email, message),
      throwsA(
        isA<MessageException>()
            .having((e) => e.canRetry, 'canRetry', isTrue)
            .having((e) => '$e', 'text', isNot(contains('secret'))),
      ),
    );
  });
}
