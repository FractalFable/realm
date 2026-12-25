import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/branding_repository.dart';

/// What is known about the venue's branding.
@immutable
sealed class BrandingState {
  const BrandingState();
}

/// The branding is on its way.
final class BrandingLoading extends BrandingState {
  /// Creates a loading state.
  const BrandingLoading();
}

/// The branding could not be fetched.
final class BrandingFailure extends BrandingState {
  /// Creates a failure caused by [error].
  const BrandingFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is BrandingFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The branding as the server knows it.
final class BrandingReady extends BrandingState {
  /// Creates a ready state for [branding].
  const BrandingReady(this.branding);

  /// Name, color, tagline and logo.
  final VenueBranding branding;

  @override
  bool operator ==(Object other) =>
      other is BrandingReady && other.branding == branding;

  @override
  int get hashCode => branding.hashCode;
}

/// Shows the venue's branding, and changes it on the server.
class BrandingCubit extends Cubit<BrandingState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onChanged] after each change, so that the app around it can
  /// follow, also if no answer came, because the server may have made it. And it
  /// calls [onRefused] when the server no longer accepts this person:
  /// their session has ended, or they are no longer an admin.
  BrandingCubit(
    this._repository, {
    required this.onChanged,
    required this.onRefused,
  }) : super(const BrandingLoading());

  final BrandingRepository _repository;

  /// Called after each change, and after one that may have worked.
  final void Function() onChanged;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  int _latestFetch = 0;

  /// Fetches the branding.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const BrandingLoading());
    await _fetch();
  }

  /// Changes the name, the color and the tagline.
  Future<ApiResult<void>> save(SaveBrandingRequest request) =>
      _change(() => _repository.save(request));

  /// Gives the venue a logo.
  Future<ApiResult<void>> setLogo(SetLogoRequest request) =>
      _change(() => _repository.setLogo(request));

  /// Leaves the venue without a logo.
  Future<ApiResult<void>> deleteLogo() => _change(_repository.deleteLogo);

  /// Returns once the new branding is here too, unless another change follows.
  Future<ApiResult<void>> _change(
    Future<ApiResult<void>> Function() send,
  ) async {
    final result = await send();
    if (isRefusal(result.errorOrNull)) {
      onRefused(); // Also after the person has left this page.
      return result;
    }
    onChanged();
    if (!isClosed) {
      await _fetch();
    }
    return result;
  }

  Future<void> _fetch() async {
    final thisFetch = ++_latestFetch;
    final result = await _repository.fetch();
    if (isClosed || thisFetch != _latestFetch) {
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(BrandingReady(value));
      case Err(:final error) when state is! BrandingReady:
        emit(BrandingFailure(error));
      case Err():
        break; // Better the last branding than none.
    }
  }
}

/// Whether the server no longer accepts this person.
bool isRefusal(ApiError? error) => switch (error?.code) {
  .unauthorized || .forbidden => true,
  _ => false,
};
