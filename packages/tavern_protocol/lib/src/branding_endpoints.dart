import 'package:realm_protocol/realm_protocol.dart';

import 'branding.dart';

/// `POST /api/v1/branding/save`: changes the venue's name, tagline and color.
/// This and the two below are for admins. Everybody gets the branding from
/// `getVenueBootstrap`.
const saveBranding = Endpoint<SaveBrandingRequest, EmptyPayload>.post(
  '/api/v1/branding/save',
  decodeRequest: SaveBrandingRequest.fromJson,
  encodeRequest: _encodeSave,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/branding/logo`: gives the venue a logo.
const setLogo = Endpoint<SetLogoRequest, EmptyPayload>.post(
  '/api/v1/branding/logo',
  decodeRequest: SetLogoRequest.fromJson,
  encodeRequest: _encodeLogo,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// `POST /api/v1/branding/logo/delete`: leaves the venue without a logo, also
/// if its address came from a file.
const deleteLogo = Endpoint<EmptyPayload, EmptyPayload>.post(
  '/api/v1/branding/logo/delete',
  decodeRequest: EmptyPayload.fromJson,
  encodeRequest: _encodeEmpty,
  decodeResponse: EmptyPayload.fromJson,
  encodeResponse: _encodeEmpty,
);

/// Where a logo is, as a PNG file. Another logo has another id.
const logoRoute = '/api/v1/branding/logo/:id';

/// The path of the logo with this [id].
String logoPath(String id) =>
    logoRoute.replaceFirst(':id', Uri.encodeComponent(id));

Map<String, Object?> _encodeSave(SaveBrandingRequest value) => value.toJson();

Map<String, Object?> _encodeLogo(SetLogoRequest value) => value.toJson();

Map<String, Object?> _encodeEmpty(EmptyPayload value) => value.toJson();
