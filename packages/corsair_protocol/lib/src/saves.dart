import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// Longest [PutSaveRequest.data], in characters.
const int maxSaveLength = 3000000;

/// Most bytes that all saves of an account can have together.
const int maxSavedBytes = 150000000;

/// Most saves of an account, without those that are gone. Of those, the server
/// remembers as many, the last ones.
const int maxSaves = 1000;

/// Most saves that one [GetSavesRequest] can ask for.
const int maxSavesAtOnce = 20;

/// What the name of a save looks like: no spaces, and nothing outside ASCII.
final RegExp saveNamePattern = RegExp(r'^[\x21-\x7e]{1,120}$');

/// One thing that the account keeps for the player's devices, such as the
/// voyage. The server does not look into it.
@immutable
class const SaveInfoDto({
  required final String name,

  /// Goes up with each change of any save of the account.
  required final int revision,

  /// Which version of the app can read it. One that knows only lower numbers
  /// leaves it alone.
  required final int format,

  /// How many bytes it has, or `null` if it is gone.
  required final int? size,
}) {
  /// Decodes a [SaveInfoDto] from JSON.
  factory SaveInfoDto.fromJson(Map<String, Object?> json) => SaveInfoDto(
    name: json['name']! as String,
    revision: json['revision']! as int,
    format: json['format']! as int,
    size: json['size'] as int?,
  );

  /// Encodes this DTO to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'revision': revision,
    'format': format,
    'size': size,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SaveInfoDto &&
          other.name == name &&
          other.revision == revision &&
          other.format == format &&
          other.size == size);

  @override
  int get hashCode => Object.hash(name, revision, format, size);
}

/// All saves of the account, and the last ones that were deleted. The server
/// forgets others. So if one is missing that a device knows, nobody can say
/// whether it was deleted or lost, and the device keeps it.
@immutable
class ListSavesResponse {
  /// Creates a [ListSavesResponse].
  ListSavesResponse({required List<SaveInfoDto> saves})
    : saves = List.unmodifiable(saves);

  /// Decodes a [ListSavesResponse] from JSON.
  factory ListSavesResponse.fromJson(Map<String, Object?> json) =>
      ListSavesResponse(
        saves: [
          for (final raw in json['saves']! as List<Object?>)
            SaveInfoDto.fromJson(raw! as Map<String, Object?>),
        ],
      );

  /// What each of them is, without its text.
  final List<SaveInfoDto> saves;

  /// Encodes this DTO to JSON.
  Map<String, Object?> toJson() => {
    'saves': [for (final save in saves) save.toJson()],
  };
}

/// Asks for the saves called [names], at most [maxSavesAtOnce].
@immutable
class GetSavesRequest {
  /// Creates a [GetSavesRequest].
  GetSavesRequest({required List<String> names})
    : names = List.unmodifiable(names);

  /// Decodes a [GetSavesRequest] from JSON.
  factory GetSavesRequest.fromJson(Map<String, Object?> json) =>
      GetSavesRequest(names: (json['names']! as List<Object?>).cast<String>());

  /// The names, each once.
  final List<String> names;

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {'names': names};
}

/// A save with its text.
@immutable
class const SaveDto({
  required final String name,
  required final int revision,
  required final int format,

  /// The text, or `null` if it is gone.
  required final String? data,
}) {
  /// Decodes a [SaveDto] from JSON.
  factory SaveDto.fromJson(Map<String, Object?> json) => SaveDto(
    name: json['name']! as String,
    revision: json['revision']! as int,
    format: json['format']! as int,
    data: json['data'] as String?,
  );

  /// Encodes this DTO to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'revision': revision,
    'format': format,
    'data': data,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SaveDto &&
          other.name == name &&
          other.revision == revision &&
          other.format == format &&
          other.data == data);

  @override
  int get hashCode => Object.hash(name, revision, format, data);
}

/// The saves that were asked for. Those that never were are missing, and those
/// for which the answer had no room, but never all of them.
@immutable
class GetSavesResponse {
  /// Creates a [GetSavesResponse].
  GetSavesResponse({required List<SaveDto> saves})
    : saves = List.unmodifiable(saves);

  /// Decodes a [GetSavesResponse] from JSON.
  factory GetSavesResponse.fromJson(Map<String, Object?> json) =>
      GetSavesResponse(
        saves: [
          for (final raw in json['saves']! as List<Object?>)
            SaveDto.fromJson(raw! as Map<String, Object?>),
        ],
      );

  /// The saves, in no particular order.
  final List<SaveDto> saves;

  /// Encodes this DTO to JSON.
  Map<String, Object?> toJson() => {
    'saves': [for (final save in saves) save.toJson()],
  };
}

/// Keeps [data] as the save [name], or says that it is gone.
///
/// Refused with a conflict if the save is not at the revision [base] any more,
/// because then another device has changed it, or if it has a newer [format].
/// The device then has to look at it first. That is also how a request whose
/// answer got lost ends when it is sent again.
@immutable
class const PutSaveRequest({
  required final String name,

  /// The revision that the device has seen, or 0 if there was no such save.
  required final int base,
  required final int format,

  /// The text, or `null` to delete it.
  required final String? data,
}) {
  /// Decodes a [PutSaveRequest] from JSON.
  factory PutSaveRequest.fromJson(Map<String, Object?> json) => PutSaveRequest(
    name: json['name']! as String,
    base: json['base']! as int,
    format: json['format']! as int,
    data: json['data'] as String?,
  );

  /// Encodes this request to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'base': base,
    'format': format,
    'data': data,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PutSaveRequest &&
          other.name == name &&
          other.base == base &&
          other.format == format &&
          other.data == data);

  @override
  int get hashCode => Object.hash(name, base, format, data);
}

/// Says what the signed-in player has saved.
const listSaves = Endpoint<EmptyPayload, ListSavesResponse>.get(
  '/api/v1/saves',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: ListSavesResponse.fromJson,
  encodeResponse: _encodeListed,
);

/// Returns saves of the signed-in player with their texts.
const getSaves = Endpoint<GetSavesRequest, GetSavesResponse>.post(
  '/api/v1/saves/get',
  decodeRequest: GetSavesRequest.fromJson,
  encodeRequest: _encodeGet,
  decodeResponse: GetSavesResponse.fromJson,
  encodeResponse: _encodeGot,
);

/// Changes a save of the signed-in player and returns what it is now.
const putSave = Endpoint<PutSaveRequest, SaveInfoDto>.post(
  '/api/v1/saves',
  decodeRequest: PutSaveRequest.fromJson,
  encodeRequest: _encodePut,
  decodeResponse: SaveInfoDto.fromJson,
  encodeResponse: _encodeInfo,
);

Map<String, Object?> _encodeEmpty(EmptyPayload v) => v.toJson();
Map<String, Object?> _encodeListed(ListSavesResponse v) => v.toJson();
Map<String, Object?> _encodeGet(GetSavesRequest v) => v.toJson();
Map<String, Object?> _encodeGot(GetSavesResponse v) => v.toJson();
Map<String, Object?> _encodePut(PutSaveRequest v) => v.toJson();
Map<String, Object?> _encodeInfo(SaveInfoDto v) => v.toJson();
