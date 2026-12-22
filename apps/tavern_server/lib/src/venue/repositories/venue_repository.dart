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
}) {
  /// When the venue is open. Empty if the operator has not said.
  final OpeningHoursDto openingHours = openingHours ?? OpeningHoursDto();

  @override
  bool operator ==(Object other) =>
      other is Venue &&
      other.branding == branding &&
      other.openingHours == openingHours;

  @override
  int get hashCode => Object.hash(branding, openingHours);

  @override
  String toString() => 'Venue($branding, $openingHours)';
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
        : OpeningHoursDto.fromJson({
            'specialDays': const <Object?>[],
            ..._object(json, 'openingHours'),
          }),
  );
});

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
