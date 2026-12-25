import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'json_fields.dart';

/// Changes what the venue is called and how its apps look. Its logo stays.
@immutable
class const SaveBrandingRequest({
  required final String name,

  /// The color that all others in the apps follow from. Opaque.
  required final int primaryColorArgb,

  /// Under the name, or `null`.
  required final String? tagline,
}) {
  /// Decodes a [SaveBrandingRequest] from JSON.
  factory SaveBrandingRequest.fromJson(Map<String, Object?> json) =>
      SaveBrandingRequest(
        name: field(json, 'name'),
        primaryColorArgb: field(json, 'primaryColorArgb'),
        tagline: field(json, 'tagline'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'primaryColorArgb': primaryColorArgb,
    'tagline': ?tagline,
  };
}

/// Gives the venue a logo, instead of the one it had.
@immutable
class const SetLogoRequest({
  /// A PNG file.
  required final Uint8List logo,
}) {
  /// Decodes a [SetLogoRequest] from JSON.
  factory SetLogoRequest.fromJson(Map<String, Object?> json) =>
      SetLogoRequest(logo: bytesField(json, 'logo'));

  /// Serializes this request to JSON, with the file as Base64.
  Map<String, Object?> toJson() => {'logo': base64Encode(logo)};
}
