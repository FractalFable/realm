import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import '../../db/venue_clock.dart';

/// A reservation as the guest sees it, without the token.
typedef GuestReservation = ({
  DateTime at,
  int guests,
  ReservationStatus status,
});

/// A message about an answer that is due.
typedef WaitingMessage = ({
  String id,
  MessageChannel channel,

  /// The guest's email address or phone number.
  String to,
  GuestLanguage language,
  GuestReservation reservation,

  /// How often the server has tried, with this time.
  int tries,
});

/// Stores in Postgres which tables guests want to come to.
class ReservationRepository(final Pool<void> _database) {
  /// How many can wait for an answer. Anybody on the internet can send one, and
  /// staff would not find the real ones among more.
  static const maxWaiting = 50;

  /// How long after a try the next one may begin. Longer than any of them takes,
  /// so a message that is still being sent by then never will be.
  static const messageRetryAfter = Duration(minutes: 2);

  /// Those that are not old enough to go away.
  static const _counts = '''
(r.starts_at > @local:timestamp - make_interval(secs => @kept:int4)
  AND (r.status NOT IN ('declined', 'cancelled')
    OR r.changed_at > @moment:timestamptz
      - make_interval(secs => @closed:int4)))''';

  static Map<String, Object?> _at(VenueTime now) => {
    'local': now.local,
    'moment': now.moment,
    'kept': reservationKeptAfter.inSeconds,
    'closed': closedReservationKept.inSeconds,
  };

  /// Stores [request], unless there is one with this token already: then that
  /// one is the answer, and not new. If there is a [refusal], it is the answer
  /// to every one that is new.
  Future<ApiResult<({GuestReservation reservation, bool isNew})>> add(
    RequestReservationRequest request, {
    required Uint8List tokenHash,
    required VenueTime now,
    required ApiError? refusal,
  }) => _database.runTx((tx) async {
    // One at a time, or many at once would all find room. Reading goes on.
    await tx.execute('LOCK TABLE reservations IN SHARE ROW EXCLUSIVE MODE');
    final known = await _read(tx, [tokenHash], now);
    if (known.values.firstOrNull case final reservation?) {
      return Ok((reservation: reservation, isNew: false));
    }
    if (refusal != null) {
      return Err(refusal);
    }
    final waiting = await tx.execute(
      Sql.named('''
SELECT count(*)::int4 FROM reservations r
WHERE r.status = 'requested' AND $_counts'''),
      parameters: _at(now),
    );
    if (waiting.single.single! as int >= maxWaiting) {
      return Err(_tooManyWaiting);
    }
    // One with this token can be left that no longer counts.
    await _forgetOld(tx, now);
    await tx.execute(
      Sql.named('''
INSERT INTO reservations
  (token_hash, starts_at, guests, name, phone, note, email, language,
    changed_at)
VALUES (@hash:bytea, @at:timestamp, @guests:int4, @name:text, @phone:text,
  @note:text, @email:text, @language:text, @moment:timestamptz)'''),
      parameters: {
        'hash': tokenHash,
        'at': request.at,
        'guests': request.guests,
        'name': request.name,
        'phone': request.phone,
        'note': request.note,
        'email': request.email,
        'language': request.language?.name,
        'moment': now.moment,
      },
    );
    return Ok((
      reservation: (
        at: request.at,
        guests: request.guests,
        status: ReservationStatus.requested,
      ),
      isNew: true,
    ));
  });

  /// The reservations with these token hashes, by the index of the hash.
  Future<Map<int, GuestReservation>> withTokens(
    List<Uint8List> hashes,
    VenueTime now,
  ) => _read(_database, hashes, now);

  static Future<Map<int, GuestReservation>> _read(
    Session session,
    List<Uint8List> hashes,
    VenueTime now,
  ) async {
    final rows = await session.execute(
      Sql.named('''
SELECT h.index::int4, r.starts_at, r.guests, r.status
FROM unnest(@hashes:_bytea) WITH ORDINALITY h (hash, index)
JOIN reservations r ON r.token_hash = h.hash
WHERE $_counts
ORDER BY r.starts_at, r.id'''),
      parameters: {'hashes': hashes, ..._at(now)},
    );
    return {
      for (final row in rows)
        (row[0]! as int) - 1: (
          at: row[1]! as DateTime,
          guests: row[2]! as int,
          status: .fromName(row[3]! as String),
        ),
    };
  }

  /// An earlier message says nothing about the new status. One that is on its way
  /// goes out, but nobody waits for it.
  static const _noMessage = '''
message_id = NULL, message_channel = NULL, message_state = NULL,
  message_due_at = NULL, message_tries = 0''';

  /// The guest does not come after all. Returns whether that is new.
  Future<ApiResult<({GuestReservation reservation, bool isNew})>> cancel(
    Uint8List tokenHash,
    VenueTime now,
  ) => _database.runTx((tx) async {
    await tx.execute(
      Sql.named('SELECT FROM reservations WHERE token_hash = @hash FOR UPDATE'),
      parameters: {'hash': tokenHash},
    );
    final found = (await _read(tx, [tokenHash], now)).values.firstOrNull;
    if (found == null) {
      return Err(_notFound);
    }
    if (found.status == .cancelled) {
      return Ok((reservation: found, isNew: false));
    }
    if (!found.status.isOpen) {
      return Err(_cannotChange);
    }
    await tx.execute(
      Sql.named('''
UPDATE reservations SET status = 'cancelled', table_id = NULL,
  changed_at = @moment:timestamptz, $_noMessage
WHERE token_hash = @hash:bytea'''),
      parameters: {'hash': tokenHash, 'moment': now.moment},
    );
    return Ok((
      reservation: (
        at: found.at,
        guests: found.guests,
        status: ReservationStatus.cancelled,
      ),
      isNew: true,
    ));
  });

  /// Everything that guests have asked for, by time, and all tables.
  Future<ReservationListDto> all(VenueTime now) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT r.id::text, r.starts_at, r.guests, r.name::text, r.phone, r.note::text,
  r.status, r.table_id::text, r.email, r.message_channel, r.message_state
FROM reservations r WHERE $_counts
ORDER BY r.starts_at, r.id'''),
      parameters: _at(now),
    );
    final tables = await _database.execute(
      '''
SELECT id::text, name::text, zone::text FROM venue_tables
ORDER BY zone COLLATE natural_order NULLS FIRST, name COLLATE natural_order, id''',
    );
    return ReservationListDto(
      now: now.local,
      reservations: [
        for (final row in rows)
          ReservationDto(
            id: row[0]! as String,
            at: row[1]! as DateTime,
            guests: row[2]! as int,
            name: row[3]! as String,
            phone: row[4]! as String,
            note: row[5] as String?,
            status: .fromName(row[6]! as String),
            tableId: row[7] as String?,
            email: row[8] as String?,
            message: switch ((row[9], row[10])) {
              (final String channel, final String state) =>
                ReservationMessageDto(
                  channel: .fromName(channel),
                  state: state == 'sending' ? .waiting : .fromName(state),
                ),
              _ => null,
            },
          ),
      ],
      tables: [
        for (final row in tables)
          ReservationTableDto(
            id: row[0]! as String,
            table: GuestTableDto(
              name: row[1]! as String,
              zone: row[2] as String?,
            ),
          ),
      ],
    );
  }

  /// Stores what staff say. Returns whether that is new.
  ///
  /// If it is a new answer to the guest, a message about it waits from now on,
  /// through one of [channels]: an email if they have given an address, and
  /// otherwise a text message.
  Future<ApiResult<bool>> answer(
    AnswerReservationRequest request,
    VenueTime now, {
    Set<MessageChannel> channels = const {},
  }) => _database.runTx((tx) async {
    final AnswerReservationRequest(:id, :status) = request;
    final table = status == .declined ? null : request.tableId;
    if (!isUuid(id)) {
      return Err(_notFound);
    }
    // The table first, as when somebody deletes it.
    if (table != null) {
      final tables = isUuid(table)
          ? await tx.execute(
              Sql.named('''
SELECT FROM venue_tables WHERE id = @id:uuid FOR KEY SHARE'''),
              parameters: {'id': table},
            )
          : const <Object>[];
      if (tables.isEmpty) {
        return Err(_noTable);
      }
    }
    final rows = await tx.execute(
      Sql.named('''
SELECT r.status, r.table_id::text, r.starts_at, r.email IS NOT NULL
FROM reservations r
WHERE r.id = @id:uuid AND $_counts FOR UPDATE'''),
      parameters: {'id': id, ..._at(now)},
    );
    if (rows.isEmpty) {
      return Err(_notFound);
    }
    final [
      name as String,
      oldTable as String?,
      at as DateTime,
      hasEmail as bool,
    ] = rows.single;
    final old = ReservationStatus.fromName(name);
    if (!old.canBecome(status)) {
      return Err(_cannotChange);
    }
    if (old == status && oldTable == table) {
      return const Ok(false);
    }
    // Who is here, or should have been by now, needs no message.
    final isNews =
        status != .arrived && old != .arrived && at.isAfter(now.local);
    final channel = switch (hasEmail) {
      _ when !isNews => null,
      true when channels.contains(MessageChannel.email) => MessageChannel.email,
      _ when channels.contains(MessageChannel.sms) => MessageChannel.sms,
      _ => null,
    };
    final message = switch (channel) {
      // Only the table is another one, which the guest does not hear about.
      _ when old == status => '',
      null => ', $_noMessage',
      _ =>
        '''
, message_id = gen_random_uuid(), message_channel = '${channel.name}',
  message_state = 'waiting', message_due_at = @moment:timestamptz,
  message_tries = 0''',
    };
    await tx.execute(
      Sql.named('''
UPDATE reservations SET status = @status:text, table_id = @table:uuid,
  changed_at = @moment:timestamptz$message
WHERE id = @id:uuid'''),
      parameters: {
        'id': id,
        'status': status.name,
        'table': table,
        'moment': now.moment,
      },
    );
    return const Ok(true);
  });

  /// Gives up every message that a server was sending when it stopped, and says
  /// whether there was one. The guest may have got it, so it does not go out
  /// again, and staff get to know.
  Future<bool> stopLostMessages(VenueTime now) async {
    final rows = await _database.execute(
      Sql.named('''
UPDATE reservations SET message_state = 'failed', message_due_at = NULL
WHERE message_state = 'sending' AND message_due_at <= @moment:timestamptz'''),
      parameters: {'moment': now.moment},
    );
    return rows.affectedRows > 0;
  }

  /// Takes the message that has waited longest, if one is due. No other server
  /// gets it. Call [postponeMessage] or [finishMessage] after that.
  Future<WaitingMessage?> claimMessage(VenueTime now) async {
    final rows = await _database.execute(
      Sql.named('''
UPDATE reservations SET message_state = 'sending',
  message_tries = message_tries + 1,
  message_due_at = @moment:timestamptz + make_interval(secs => @pause:int4)
WHERE id = (
  SELECT id FROM reservations
  WHERE message_state = 'waiting' AND message_due_at <= @moment:timestamptz
  ORDER BY message_due_at, id LIMIT 1 FOR UPDATE SKIP LOCKED
)
RETURNING message_id::text, message_channel, email, phone, language, starts_at,
  guests, status, message_tries'''),
      parameters: {'moment': now.moment, 'pause': messageRetryAfter.inSeconds},
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.single;
    final channel = MessageChannel.fromName(row[1]! as String);
    return (
      id: row[0]! as String,
      channel: channel,
      to: switch (channel) {
        .email => row[2]! as String,
        .sms => row[3]! as String,
      },
      language: GuestLanguage.values.asNameMap()[row[4]] ?? .en,
      reservation: (
        at: row[5]! as DateTime,
        guests: row[6]! as int,
        status: ReservationStatus.fromName(row[7]! as String),
      ),
      tries: row[8]! as int,
    );
  }

  /// Lets the message [id] wait for [messageRetryAfter], because no service has
  /// taken it. Does nothing if there is a newer one, or none any more.
  Future<void> postponeMessage(String id, VenueTime now) => _database.execute(
    Sql.named('''
UPDATE reservations SET message_state = 'waiting',
  message_due_at = @moment:timestamptz + make_interval(secs => @pause:int4)
WHERE message_id = @id:uuid'''),
    parameters: {
      'id': id,
      'moment': now.moment,
      'pause': messageRetryAfter.inSeconds,
    },
  );

  /// Notes that the message [id] is [state] for good. Does nothing if there is a
  /// newer one, or none any more.
  Future<void> finishMessage(String id, MessageState state) =>
      _database.execute(
        Sql.named('''
UPDATE reservations SET message_state = @state:text, message_due_at = NULL
WHERE message_id = @id:uuid'''),
        parameters: {'id': id, 'state': state.name},
      );

  /// Deletes what nobody needs any more, with the names and phone numbers.
  Future<void> forgetOld(VenueTime now) => _forgetOld(_database, now);

  static Future<void> _forgetOld(Session session, VenueTime now) =>
      session.execute(
        Sql.named('DELETE FROM reservations r WHERE NOT $_counts'),
        parameters: _at(now),
      );
}

final _tooManyWaiting = ApiError(
  code: .conflict,
  message: 'Too many reservations are waiting for an answer.',
  fieldErrors: const {'reservations': 'busy'},
);
final _notFound = ApiError(code: .notFound, message: 'No such reservation.');
final _noTable = ApiError(
  code: .notFound,
  message: 'No such table.',
  fieldErrors: const {'tableId': 'unknown'},
);
final _cannotChange = ApiError(
  code: .conflict,
  message: 'This reservation cannot change like that any more.',
  fieldErrors: const {'status': 'invalid'},
);
