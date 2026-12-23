/// Whether [id] is written the way Postgres writes a `uuid`. Anything else
/// would make the query fail instead of finding nothing.
bool isUuid(String id) => _uuid.hasMatch(id);

final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
