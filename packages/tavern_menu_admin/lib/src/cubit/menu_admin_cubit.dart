import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/menu_admin_repository.dart';

/// What is known about the menu.
@immutable
sealed class MenuAdminState {
  const MenuAdminState();
}

/// The menu is on its way.
final class MenuAdminLoading extends MenuAdminState {
  /// Creates a loading state.
  const MenuAdminLoading();
}

/// The menu could not be fetched.
final class MenuAdminFailure extends MenuAdminState {
  /// Creates a failure caused by [error].
  const MenuAdminFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is MenuAdminFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The menu as the server knows it.
final class MenuAdminReady extends MenuAdminState {
  /// Creates a ready state for [menu].
  const MenuAdminReady(this.menu);

  /// Every category and item, also the ones that are sold out.
  final MenuDto menu;

  @override
  bool operator ==(Object other) =>
      other is MenuAdminReady && other.menu == menu;

  @override
  int get hashCode => menu.hashCode;
}

/// Shows the menu to staff, and changes it on the server.
///
/// Every change fetches the menu again, because others may work on it too.
class MenuAdminCubit extends Cubit<MenuAdminState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts this person for
  /// what they did: their session has ended, or they are no longer an admin.
  MenuAdminCubit(this.repository, {required this.onRefused})
    : super(const MenuAdminLoading());

  /// Where the menu comes from. Send changes through [change].
  final MenuAdminRepository repository;

  /// Called when the server refuses this person.
  final void Function() onRefused;

  int _latestFetch = 0;

  /// Fetches the menu.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const MenuAdminLoading());
    await refresh();
  }

  /// Fetches the menu again and keeps showing the last one meanwhile. If that
  /// fails, the last one stays, and this returns the error.
  Future<ApiError?> refresh() async {
    final thisFetch = ++_latestFetch;
    final result = await repository.fetch();
    if (isClosed || thisFetch != _latestFetch) {
      return null;
    }
    switch (result) {
      case Ok(:final value):
        emit(MenuAdminReady(value));
      case Err(:final error) when state is! MenuAdminReady:
        emit(MenuAdminFailure(error));
      case Err():
        break; // Better the last menu than none.
    }
    return result.errorOrNull;
  }

  /// Marks an item as sold out or available. The screen shows that at once
  /// after the answer, also if the menu cannot be fetched then.
  Future<ApiResult<void>> setAvailability(
    String id, {
    required bool isAvailable,
  }) => change((repository) async {
    final result = await repository.setAvailability(
      .new(id, isAvailable: isAvailable),
    );
    if ((result, state) case (Ok(), MenuAdminReady(:final menu))
        when !isClosed) {
      emit(
        MenuAdminReady(
          menu.copyWith(
            categories: [
              for (final category in menu.categories)
                category.copyWith(
                  items: [
                    for (final item in category.items)
                      if (item.id == id)
                        item.copyWith(isAvailable: isAvailable)
                      else
                        item,
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return result;
  });

  /// Marks an option as sold out or available, like [setAvailability].
  Future<ApiResult<void>> setOptionAvailability(
    String id, {
    required bool isAvailable,
  }) => change((repository) async {
    final result = await repository.setOptionAvailability(
      .new(id, isAvailable: isAvailable),
    );
    if ((result, state) case (Ok(), MenuAdminReady(:final menu))
        when !isClosed) {
      emit(
        MenuAdminReady(
          menu.withOptionAvailability(id, isAvailable: isAvailable),
        ),
      );
    }
    return result;
  });

  /// Makes a change with [send], and then fetches the menu.
  Future<ApiResult<void>> change(
    Future<ApiResult<void>> Function(MenuAdminRepository repository) send,
  ) async {
    final result = await send(repository);
    if (result.errorOrNull?.code case .unauthorized || .forbidden) {
      onRefused(); // Also after the person has left this section.
    } else if (!isClosed) {
      // Also after an error: the menu may be out of date, and that is why.
      unawaited(refresh());
    }
    return result;
  }
}
