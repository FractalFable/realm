import 'package:postgres/postgres.dart';

/// Opens a connection pool for a `postgres://user:password@host/name` [url].
///
/// Connections use TLS unless the URL says `?sslmode=disable`, which is only
/// safe when the database is on the same host or private container network.
/// The pool holds up to 10 connections unless it sets `max_connection_count`.
///
/// Connects on first use. Throws a [StateError] if [url] is malformed, without
/// repeating it, because it holds the password.
Pool<void> openDatabase(String url) {
  if (!_unambiguous.hasMatch(url)) {
    throw StateError(_malformed);
  }
  final separator = url.contains('?') ? '&' : '?';
  try {
    return Pool.withUrl(
      url.contains('max_connection_count=')
          ? url
          : '$url${separator}max_connection_count=10',
    );
  } on FormatException {
    throw StateError(_malformed);
    // The package reports a bad scheme or parameter this way.
    // ignore: avoid_catching_errors
  } on ArgumentError {
    throw StateError(_malformed);
  }
}

/// Refuses a raw `@`, `/`, `?`, `#` or `\` in the password. Parsing would take
/// part of the password for the host, and connection errors print the host.
final _unambiguous = RegExp(r'^postgres(ql)?://([^@/?#\\]*@)?[^@]*$');

const _malformed =
    'The database URL is not valid. Expected '
    'postgres://user:password@host:5432/name, with special characters in the '
    'password percent-encoded.';
