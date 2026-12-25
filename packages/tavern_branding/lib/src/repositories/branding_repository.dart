import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart' as api;

/// Reads and changes the venue's branding. The server lets only admins change
/// it.
abstract interface class BrandingRepository {
  /// Fetches the branding as everybody sees it now.
  Future<ApiResult<VenueBranding>> fetch();

  /// Changes the name, the color and the tagline.
  Future<ApiResult<void>> save(api.SaveBrandingRequest request);

  /// Gives the venue a logo, instead of the one it had.
  Future<ApiResult<void>> setLogo(api.SetLogoRequest request);

  /// Leaves the venue without a logo.
  Future<ApiResult<void>> deleteLogo();
}

/// Talks to the Tavern server.
final class ApiBrandingRepository implements BrandingRepository {
  /// Creates a repository that calls the server through [_api].
  const ApiBrandingRepository(this._api);

  final ApiClient _api;

  /// A phone on a slow network needs a while for a logo.
  static const _uploadTimeout = Duration(minutes: 1);

  @override
  Future<ApiResult<VenueBranding>> fetch() async {
    final result = await _api.call(api.getVenueBootstrap, const EmptyPayload());
    return result.map(
      (bootstrap) => bootstrap.brandingAt(_api.config.endpoint),
    );
  }

  @override
  Future<ApiResult<void>> save(api.SaveBrandingRequest request) =>
      _api.call(api.saveBranding, request);

  @override
  Future<ApiResult<void>> setLogo(api.SetLogoRequest request) =>
      _api.call(api.setLogo, request, timeout: _uploadTimeout);

  @override
  Future<ApiResult<void>> deleteLogo() =>
      _api.call(api.deleteLogo, const EmptyPayload());
}

/// Keeps the branding in memory. For tests and previews.
class FakeBrandingRepository implements BrandingRepository {
  /// Creates a fake that starts with [branding].
  FakeBrandingRepository(this.branding);

  /// The branding now.
  VenueBranding branding;

  /// The errors for the next calls.
  final List<ApiError> errors = [];

  /// Answers wait for this, if it is set.
  Future<void>? delay;

  @override
  Future<ApiResult<VenueBranding>> fetch() => _answer(() => branding);

  @override
  Future<ApiResult<void>> save(api.SaveBrandingRequest request) => _answer(
    () => branding = branding.copyWith(
      name: request.name,
      primaryColorArgb: request.primaryColorArgb,
      tagline: () => request.tagline,
    ),
  );

  @override
  Future<ApiResult<void>> setLogo(api.SetLogoRequest request) => _answer(
    () => branding = branding.copyWith(
      logoUrl: () => Uri(
        scheme: 'https',
        host: 'example.com',
        path: api.logoPath('${request.logo.length}'),
      ),
    ),
  );

  @override
  Future<ApiResult<void>> deleteLogo() =>
      _answer(() => branding = branding.copyWith(logoUrl: () => null));

  Future<ApiResult<T>> _answer<T>(T Function() change) async {
    final error = errors.isEmpty ? null : errors.removeAt(0);
    await delay;
    return error == null ? Ok(change()) : Err(error);
  }
}
