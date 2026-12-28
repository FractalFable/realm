import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'tables.dart';

/// A date on which guests can ask for a table.
@immutable
class ReservationDayDto({
  /// As midnight UTC.
  required final DateTime date,
  required List<int> times,
}) {
  /// Decodes a [ReservationDayDto] from JSON.
  factory ReservationDayDto.fromJson(Map<String, Object?> json) =>
      ReservationDayDto(
        date: dateField(json, 'date'),
        times: listField<String, int>(
          json,
          'times',
          (time) => OpeningPeriod.parseTime(time, 'times'),
        ),
      );

  /// When guests can come, in minutes from midnight at the venue, in order.
  final List<int> times = List.unmodifiable(times);

  /// Serializes this day to JSON, with times such as `19:30`.
  Map<String, Object?> toJson() => {
    'date': dateText(date),
    'times': [for (final time in times) OpeningPeriod.formatTime(time)],
  };

  @override
  bool operator ==(Object other) =>
      other is ReservationDayDto &&
      other.date == date &&
      listEquals(other.times, times);

  @override
  int get hashCode => Object.hash(date, Object.hashAll(times));
}

/// When guests can ask for a table.
@immutable
class ReservationTimesDto(
  List<ReservationDayDto> days, {

  /// How the venue can send guests the answer, apart from showing it in the app.
  Set<MessageChannel> channels = const {},
}) {
  /// Decodes a [ReservationTimesDto] from JSON.
  factory ReservationTimesDto.fromJson(Map<String, Object?> json) =>
      ReservationTimesDto(
        listField(json, 'days', ReservationDayDto.fromJson),
        channels: listFieldOrEmpty(
          json,
          'channels',
          MessageChannel.fromName,
        ).toSet(),
      );

  /// In order. Those on which guests cannot come are missing.
  final List<ReservationDayDto> days = List.unmodifiable(days);

  /// An email if the guest gives an address, and otherwise a text message.
  final Set<MessageChannel> channels = Set.unmodifiable(channels);

  /// Serializes these days to JSON.
  Map<String, Object?> toJson() => {
    'days': [for (final day in days) day.toJson()],
    'channels': [
      for (final channel in MessageChannel.values)
        if (channels.contains(channel)) channel.name,
    ],
  };

  @override
  bool operator ==(Object other) =>
      other is ReservationTimesDto &&
      listEquals(other.days, days) &&
      other.channels.length == channels.length &&
      other.channels.containsAll(channels);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(days), Object.hashAllUnordered(channels));
}

/// Asks the staff to keep a table free.
@immutable
class RequestReservationRequest({
  /// Made by the guest's app, so that sending this twice is one wish. It is
  /// also what shows the guest the answer.
  required final OrderToken token,

  /// When the guests come, by the venue's own clock, as if that were UTC.
  required final DateTime at,
  required final int guests,
  required final String name,

  required final String phone,
  final String? note,

  /// Where the answer goes, if the venue can send emails.
  final String? email,

  /// The language of the answer.
  final GuestLanguage? language,
}) {
  this {
    if (guests < 1 || guests > maxReservationGuests) {
      throw ArgumentError.value(
        guests,
        'guests',
        'Expected 1 to $maxReservationGuests people.',
      );
    }
    if (normalizeReservationName(name) != name) {
      throw ArgumentError.value('...', 'name', 'Expected one short line.');
    }
    if (normalizePhone(phone) != phone) {
      throw ArgumentError.value('...', 'phone', 'Expected a phone number.');
    }
    if (note case final text?
        when normalizeOrderNote(text) != text || !isOrderNoteShort(text)) {
      throw ArgumentError.value('...', 'note', 'Expected one short line.');
    }
    if (email case final address?
        when normalizeGuestEmail(address) != address) {
      throw ArgumentError.value('...', 'email', 'Expected an email address.');
    }
  }

  /// Decodes a [RequestReservationRequest] from JSON.
  factory RequestReservationRequest.fromJson(Map<String, Object?> json) =>
      RequestReservationRequest(
        token: OrderToken.fromJson(json['token']),
        at: _timeField(json, 'at'),
        guests: field(json, 'guests'),
        name: _personalField(json, 'name'),
        phone: _personalField(json, 'phone'),
        note: _personalField(json, 'note'),
        email: _personalField(json, 'email'),
        // An app that is newer than the server may know more languages.
        language: GuestLanguage.values
            .asNameMap()[field<String?>(json, 'language')],
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'token': token.toJson(),
    'at': _timeText(at),
    'guests': guests,
    'name': name,
    'phone': phone,
    'note': ?note,
    'email': ?email,
    'language': ?language?.name,
  };
}

/// Asks what became of the reservations with these tokens.
@immutable
class MyReservationsRequest(List<OrderToken> tokens) {
  this {
    if (tokens.length > maxTokens) {
      throw ArgumentError.value(tokens.length, 'tokens', 'Too many tokens.');
    }
  }

  /// Decodes a [MyReservationsRequest] from JSON.
  factory MyReservationsRequest.fromJson(Map<String, Object?> json) =>
      MyReservationsRequest(listField(json, 'tokens', OrderToken.fromJson));

  /// The most tokens in one request.
  static const maxTokens = 10;

  /// What the guest's app remembers.
  final List<OrderToken> tokens = List.unmodifiable(tokens);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tokens': [for (final token in tokens) token.toJson()],
  };
}

/// Says that a guest does not come after all.
@immutable
class const CancelReservationRequest(final OrderToken token) {
  /// Decodes a [CancelReservationRequest] from JSON.
  factory CancelReservationRequest.fromJson(Map<String, Object?> json) =>
      CancelReservationRequest(OrderToken.fromJson(json['token']));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'token': token.toJson()};
}

/// A reservation as the guest sees it.
@immutable
class const MyReservationDto({
  required final OrderToken token,

  /// When the guests come, by the venue's own clock, as if that were UTC.
  required final DateTime at,
  required final int guests,
  required final ReservationStatus status,
}) {
  /// Decodes a [MyReservationDto] from JSON.
  factory MyReservationDto.fromJson(Map<String, Object?> json) =>
      MyReservationDto(
        token: OrderToken.fromJson(json['token']),
        at: _timeField(json, 'at'),
        guests: field(json, 'guests'),
        status: ReservationStatus.fromName(field(json, 'status')),
      );

  /// Serializes this reservation to JSON.
  Map<String, Object?> toJson() => {
    'token': token.toJson(),
    'at': _timeText(at),
    'guests': guests,
    'status': status.name,
  };

  @override
  bool operator ==(Object other) =>
      other is MyReservationDto &&
      other.token == token &&
      other.at == at &&
      other.guests == guests &&
      other.status == status;

  @override
  int get hashCode => Object.hash(token, at, guests, status);
}

/// The reservations of one guest.
@immutable
class MyReservationsDto(List<MyReservationDto> reservations) {
  /// Decodes a [MyReservationsDto] from JSON.
  factory MyReservationsDto.fromJson(Map<String, Object?> json) =>
      MyReservationsDto(
        listField(json, 'reservations', MyReservationDto.fromJson),
      );

  /// By time. Those that the server no longer has are missing.
  final List<MyReservationDto> reservations = List.unmodifiable(reservations);

  /// Serializes these reservations to JSON.
  Map<String, Object?> toJson() => {
    'reservations': [
      for (final reservation in reservations) reservation.toJson(),
    ],
  };

  @override
  bool operator ==(Object other) =>
      other is MyReservationsDto &&
      listEquals(other.reservations, reservations);

  @override
  int get hashCode => Object.hashAll(reservations);
}

/// What the server sent a guest about the answer, or still has to send.
@immutable
class const ReservationMessageDto({
  required final MessageChannel channel,
  required final MessageState state,
}) {
  /// Decodes a [ReservationMessageDto] from JSON.
  factory ReservationMessageDto.fromJson(Map<String, Object?> json) =>
      ReservationMessageDto(
        channel: MessageChannel.fromName(field(json, 'channel')),
        state: MessageState.fromName(field(json, 'state')),
      );

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'channel': channel.name,
    'state': state.name,
  };

  @override
  bool operator ==(Object other) =>
      other is ReservationMessageDto &&
      other.channel == channel &&
      other.state == state;

  @override
  int get hashCode => Object.hash(channel, state);
}

/// A reservation as staff see it.
@immutable
class const ReservationDto({
  required final String id,

  /// When the guests come, by the venue's own clock, as if that were UTC.
  required final DateTime at,
  required final int guests,
  required final String name,
  required final String phone,
  required final String? note,
  required final ReservationStatus status,

  /// The table that staff keep free, or `null` if they have not chosen one.
  required final String? tableId,

  /// Where the answer goes, if the guest wants an email.
  final String? email,

  /// The message about the current [status], or `null` if there is none. Then the
  /// guest sees the answer only in the app.
  final ReservationMessageDto? message,
}) {
  /// Decodes a [ReservationDto] from JSON.
  factory ReservationDto.fromJson(Map<String, Object?> json) => ReservationDto(
    id: field(json, 'id'),
    at: _timeField(json, 'at'),
    guests: field(json, 'guests'),
    name: field(json, 'name'),
    phone: field(json, 'phone'),
    note: field(json, 'note'),
    status: ReservationStatus.fromName(field(json, 'status')),
    tableId: field(json, 'tableId'),
    email: field(json, 'email'),
    message: switch (field<Map<String, Object?>?>(json, 'message')) {
      null => null,
      final message => ReservationMessageDto.fromJson(message),
    },
  );

  /// Serializes this reservation to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'at': _timeText(at),
    'guests': guests,
    'name': name,
    'phone': phone,
    'note': ?note,
    'status': status.name,
    'tableId': ?tableId,
    'email': ?email,
    'message': ?message?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is ReservationDto &&
      other.id == id &&
      other.at == at &&
      other.guests == guests &&
      other.name == name &&
      other.phone == phone &&
      other.note == note &&
      other.status == status &&
      other.tableId == tableId &&
      other.email == email &&
      other.message == message;

  @override
  int get hashCode => Object.hashAll([
    id,
    at,
    guests,
    name,
    phone,
    note,
    status,
    tableId,
    email,
    message,
  ]);

  /// Without what is known about the guest, which must not end up in a log.
  @override
  String toString() => 'ReservationDto($id, $at, $guests, ${status.name})';
}

/// A table that staff can keep free.
@immutable
class const ReservationTableDto({
  required final String id,
  required final GuestTableDto table,
}) {
  /// Decodes a [ReservationTableDto] from JSON.
  factory ReservationTableDto.fromJson(Map<String, Object?> json) =>
      ReservationTableDto(
        id: field(json, 'id'),
        table: GuestTableDto.fromJson(field(json, 'table')),
      );

  /// Serializes this table to JSON.
  Map<String, Object?> toJson() => {'id': id, 'table': table.toJson()};

  @override
  bool operator ==(Object other) =>
      other is ReservationTableDto && other.id == id && other.table == table;

  @override
  int get hashCode => Object.hash(id, table);
}

/// Every reservation that the server still has, for staff.
@immutable
class ReservationListDto({
  /// What the venue's own clock shows, as if that were UTC.
  required final DateTime now,
  required List<ReservationDto> reservations,
  required List<ReservationTableDto> tables,
}) {
  /// Decodes a [ReservationListDto] from JSON.
  factory ReservationListDto.fromJson(Map<String, Object?> json) =>
      ReservationListDto(
        now: _timeField(json, 'now'),
        reservations: listField(json, 'reservations', ReservationDto.fromJson),
        tables: listField(json, 'tables', ReservationTableDto.fromJson),
      );

  /// By time.
  final List<ReservationDto> reservations = List.unmodifiable(reservations);

  /// All tables of the venue, in the order to show them.
  final List<ReservationTableDto> tables = List.unmodifiable(tables);

  /// Serializes this list to JSON.
  Map<String, Object?> toJson() => {
    'now': _timeText(now),
    'reservations': [
      for (final reservation in reservations) reservation.toJson(),
    ],
    'tables': [for (final table in tables) table.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is ReservationListDto &&
      other.now == now &&
      listEquals(other.reservations, reservations) &&
      listEquals(other.tables, tables);

  @override
  int get hashCode =>
      Object.hash(now, Object.hashAll(reservations), Object.hashAll(tables));
}

/// Says what staff do about a reservation, see [ReservationStatus.canBecome].
@immutable
class const AnswerReservationRequest({
  required final String id,
  required final ReservationStatus status,

  /// The table from now on, or `null` for none.
  required final String? tableId,
}) {
  /// Decodes an [AnswerReservationRequest] from JSON.
  factory AnswerReservationRequest.fromJson(Map<String, Object?> json) =>
      AnswerReservationRequest(
        id: field(json, 'id'),
        status: ReservationStatus.fromName(field(json, 'status')),
        tableId: field(json, 'tableId'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'status': status.name,
    'tableId': ?tableId,
  };
}

/// Like [field], but an error does not repeat what somebody typed.
T _personalField<T>(Map<String, Object?> json, String key) =>
    switch (json[key]) {
      final T value => value,
      _ => throw ArgumentError.value('...', key, 'Expected $T.'),
    };

/// Reads [key] as a time on the venue's clock, such as `2026-12-25T19:30`.
DateTime _timeField(Map<String, Object?> json, String key) {
  final text = field<String>(json, key);
  final time = DateTime.tryParse('$text:00Z');
  if (time == null || _timeText(time) != text) {
    throw ArgumentError.value(text, key, 'Expected YYYY-MM-DDTHH:MM.');
  }
  return time;
}

String _timeText(DateTime time) => time.toIso8601String().substring(0, 16);
