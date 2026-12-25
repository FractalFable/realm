import 'dart:io';

import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../config/json_file.dart';

/// What the operator says about the venue.
@immutable
class Venue({
  required final VenueBranding branding,
  OpeningHoursDto? openingHours,

  /// The id of the logo that an admin uploaded, or `null` if there is none. It
  /// wins over the address in [branding].
  final String? logoId,
}) {
  /// When the venue is open. Empty if the operator has not said.
  final OpeningHoursDto openingHours = openingHours ?? OpeningHoursDto();

  @override
  bool operator ==(Object other) =>
      other is Venue &&
      other.branding == branding &&
      other.openingHours == openingHours &&
      other.logoId == logoId;

  @override
  int get hashCode => Object.hash(branding, openingHours, logoId);

  @override
  String toString() => 'Venue($branding, $openingHours, $logoId)';
}

/// Where the server reads the venue's details from.
abstract interface class VenueRepository {
  /// The current details, or a neutral placeholder if there are none yet.
  Future<Venue> load();
}

/// Serves details held in memory. The default is a neutral placeholder.
final class InMemoryVenueRepository implements VenueRepository {
  /// Creates a repository that always returns [venue].
  InMemoryVenueRepository([Venue? venue]) : _venue = venue ?? placeholder;

  /// Stands in until the operator enters the real details.
  static final placeholder = Venue(
    branding: VenueBranding(
      name: 'Example Venue',
      primaryColorArgb: 0xFF6B2D5C,
    ),
  );

  final Venue _venue;

  @override
  Future<Venue> load() async => _venue;
}

/// Reads the venue's details from a JSON [file] such as `example/example_venue.json`.
///
/// Throws a [FormatException] naming the file if it is missing or not valid.
/// A misspelled setting counts as not valid, so that it is not silently lost.
Venue readVenueFile(File file) => readJsonFile(file, (json) {
  _allowOnly(json, const {'branding', 'openingHours'});
  final branding = _object(json, 'branding');
  _allowOnly(branding, const {'name', 'primaryColor', 'tagline', 'logoUrl'});
  return Venue(
    branding: VenueBranding.fromJson({
      ...branding,
      'primaryColorArgb': _parseColor(branding['primaryColor']),
    }),
    openingHours: json['openingHours'] == null
        ? null
        : _readHours(_object(json, 'openingHours')),
  );
});

OpeningHoursDto _readHours(Map<String, Object?> json) {
  _allowOnly(json, const {'weekly', 'specialDays'});
  final hours = OpeningHoursDto.fromJson({
    'specialDays': const <Object?>[],
    ...json,
  });
  // Decoded without errors, so every day and period has the right type.
  final specialDays = _objects(json['specialDays'] ?? const <Object?>[]);
  for (final day in specialDays) {
    _allowOnly(day, const {'date', 'note', 'periods'});
  }
  for (final periods in [
    ..._object(json, 'weekly').values,
    for (final day in specialDays) day['periods'],
  ]) {
    for (final period in _objects(periods)) {
      _allowOnly(period, const {'opens', 'closes'});
    }
  }
  return hours;
}

Iterable<Map<String, Object?>> _objects(Object? list) =>
    (list! as List<Object?>).cast();

void _allowOnly(Map<String, Object?> json, Set<String> allowed) {
  for (final key in json.keys) {
    if (!allowed.contains(key)) {
      throw FormatException(
        'Unknown setting "$key". Expected one of: ${allowed.join(', ')}.',
      );
    }
  }
}

Map<String, Object?> _object(Map<String, Object?> json, String key) =>
    switch (json[key]) {
      final Map<String, Object?> value => value,
      _ => throw FormatException('"$key" must be a JSON object.'),
    };

/// Reads a web color such as `#6B2D5C` as an opaque ARGB number.
int _parseColor(Object? value) => switch (value) {
  final String text when RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(text) =>
    0xFF000000 | int.parse(text.substring(1), radix: 16),
  _ => throw const FormatException(
    '"primaryColor" must be a color such as "#6B2D5C".',
  ),
};
