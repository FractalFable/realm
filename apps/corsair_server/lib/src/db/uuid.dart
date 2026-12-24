/// Whether [id] matches Postgres's canonical lowercase UUID format.
bool isUuid(String id) => _uuid.hasMatch(id);

final _uuid = RegExp(
  r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  caseSensitive: false,
);
