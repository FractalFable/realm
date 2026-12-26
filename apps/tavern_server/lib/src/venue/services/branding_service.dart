import 'dart:typed_data';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/postgres_venue_repository.dart';
import 'png.dart';

/// Changes what the venue is called and how its apps look. The account `by` is
/// who does it.
class BrandingService(final PostgresVenueRepository _venue) {
  /// Changes the name, the color and the tagline.
  Future<ApiResult<void>> save(
    SaveBrandingRequest request, {
    required String by,
  }) async {
    final name = normalizeVenueName(request.name);
    final tagline = switch (request.tagline) {
      null => null,
      final text => normalizeTagline(text),
    };
    final errors = {
      if (name == null) 'name': 'invalid',
      if (request.tagline != null && tagline == null) 'tagline': 'invalid',
      if (!isVenueColor(request.primaryColorArgb))
        'primaryColorArgb': 'invalid',
    };
    if (name == null || errors.isNotEmpty) {
      return _refuse(errors);
    }
    await _venue.saveBranding(
      name: name,
      primaryColorArgb: request.primaryColorArgb,
      tagline: tagline,
      by: by,
    );
    return const Ok(null);
  }

  /// Gives the venue a logo, without what the file says besides the picture.
  Future<ApiResult<void>> setLogo(
    SetLogoRequest request, {
    required String by,
  }) async {
    final logo = cleanPng(request.logo);
    if (logo == null ||
        logo.width > maxLogoSide ||
        logo.height > maxLogoSide ||
        logo.file.length > maxLogoBytes) {
      return _refuse(const {'logo': 'invalid'});
    }
    await _venue.setLogo(logo.file, by: by);
    return const Ok(null);
  }

  /// Leaves the venue without a logo.
  Future<ApiResult<void>> deleteLogo({required String by}) async {
    await _venue.deleteLogo(by: by);
    return const Ok(null);
  }

  /// The PNG file of the logo with this [id], or `null` if the venue does not
  /// have it (any more).
  Future<Uint8List?> logoFile(String id) => _venue.logoFile(id);

  /// How wide and high the logo with this [id] is, if it can be the icon of an
  /// app: browsers take only a square one.
  Future<int?> iconSide(String id) async {
    final file = await logoFile(id);
    final logo = file == null ? null : cleanPng(file);
    return logo != null && logo.width == logo.height ? logo.width : null;
  }

  static ApiResult<void> _refuse(Map<String, String> errors) => Err(
    ApiError(
      code: .validationFailed,
      message: 'Check ${errors.keys.join(', ')}.',
      fieldErrors: errors,
    ),
  );
}
