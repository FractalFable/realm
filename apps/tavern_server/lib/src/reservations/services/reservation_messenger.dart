import 'package:tavern_core/tavern_core.dart';

import '../../db/venue_clock.dart';
import '../../messages/message_sender.dart';
import '../../messages/message_service.dart';
import '../../venue/repositories/venue_repository.dart';
import '../repositories/reservation_repository.dart';
import 'reservation_message_texts.dart';

/// Tells guests what staff have answered, by email or text message. The answer
/// and its message are stored together, so a server that stops
/// forgets none.
class ReservationMessenger(
  final ReservationRepository _reservations,
  final MessageService _messages,
  final VenueRepository _venue,
  final VenueClock _clock, {

  /// Where guests reach the venue's website.
  required final Uri? _publicUrl,

  /// Called when a message went out or failed, such as to tell the staff's
  /// screens.
  final void Function()? _onChanged,

  /// Told about every failure.
  final void Function(Object error)? _onError,
}) {
  /// After this many tries, staff have to call the guest.
  static const maxTries = 5;

  Future<void>? _running;
  bool _hasMore = false;
  bool _isClosed = false;

  /// How guests can get an answer now.
  Future<Set<MessageChannel>> channels() => _messages.channels();

  /// Sends every message that is due, one after the other, so that a guest gets
  /// two answers in the right order. Never fails.
  Future<void> sendDue() {
    // The one that runs may have looked just before this message was stored.
    _hasMore = true;
    return _running ??= _run();
  }

  /// Waits for the message that is just going out, and sends no more.
  Future<void> close() async {
    _isClosed = true;
    await _running;
  }

  Future<void> _run() async {
    while (_hasMore && !_isClosed) {
      _hasMore = false;
      try {
        if (await _reservations.stopLostMessages(await _clock.now())) {
          _onChanged?.call();
        }
        while (!_isClosed) {
          // Everything that can fail comes before the claim: a claimed message
          // that was not finished counts as lost.
          final now = await _clock.now();
          final venueName = (await _venue.load()).branding.name;
          final message = await _reservations.claimMessage(now);
          if (message == null) {
            break;
          }
          if (await _send(message, venueName, now) case final state?) {
            await _reservations.finishMessage(message.id, state);
            _onChanged?.call();
          } else {
            await _reservations.postponeMessage(message.id, now);
          }
        }
        // The next round has to come, whatever went wrong in this one.
        // ignore: avoid_catches_without_on_clauses
      } catch (e) {
        // Not its words, which could quote a guest.
        _onError?.call(e.runtimeType);
      }
    }
    // At once, or a message that is stored right now waits for the next round.
    _running = null;
  }

  /// Returns how it went, or `null` to try again later.
  Future<MessageState?> _send(
    WaitingMessage message,
    String venueName,
    VenueTime now,
  ) async {
    final (:id, :channel, :to, :language, :reservation, :tries) = message;
    if (tries > maxTries || !reservation.at.isAfter(now.local)) {
      return .failed;
    }
    final email = reservationEmail(
      reservation,
      venueName: venueName,
      language: language,
      website: _publicUrl,
    );
    try {
      await _messages.send(
        channel,
        OutgoingMessage(
          id: id,
          to: to,
          fromName: venueName,
          subject: email.subject,
          text: switch (channel) {
            .email => email.text,
            .sms => reservationSms(
              reservation,
              venueName: venueName,
              language: language,
            ),
          },
        ),
      );
      return .sent;
    } on MessageException catch (e) {
      _onError?.call(e.reason);
      return e.canRetry && tries < maxTries ? null : .failed;
    }
  }
}
