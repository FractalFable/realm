import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../repositories/fiscal_repository.dart';

/// What is known about how the till is set up.
@immutable
sealed class FiscalSetupState {
  const FiscalSetupState();
}

/// The setup is on its way.
final class FiscalSetupLoading extends FiscalSetupState {
  /// Creates a loading state.
  const FiscalSetupLoading();
}

/// The setup could not be fetched.
final class FiscalSetupFailure extends FiscalSetupState {
  /// Creates a failure caused by [error].
  const FiscalSetupFailure(this.error);

  /// Why it failed.
  final ApiError error;

  @override
  bool operator ==(Object other) =>
      other is FiscalSetupFailure && other.error == error;

  @override
  int get hashCode => error.hashCode;
}

/// The setup, and what the admin has changed but not saved yet.
final class FiscalSetupReady extends FiscalSetupState {
  /// Creates a ready state.
  const FiscalSetupReady({
    required this.setup,
    required this.menu,
    required this.draft,
    this.isBusy = false,
    this.isUncertain = false,
  });

  /// The setup as the server has it.
  final FiscalSetupDto setup;

  /// The menu, whose items need articles.
  final MenuDto menu;

  /// The settings as the admin wants them.
  final FiscalSettingsDto draft;

  /// Whether it talks to the server. The [draft] cannot change then.
  final bool isBusy;

  /// Whether the server may have saved something else than [setup] says,
  /// because its answer got lost.
  final bool isUncertain;

  /// Whether there is something to save.
  bool get isChanged => isUncertain || draft != setup.settings;

  /// Whether saving can turn the till on.
  bool get turnsOn => draft.isOn && (isUncertain || !setup.settings.isOn);

  /// Whether the till can be turned on.
  bool get hasPaymentMethods =>
      _isUsable(draft.cashMethodId) && _isUsable(draft.cardMethodId);

  bool _isUsable(String? id) => id != null && !isGone(id);

  /// Whether the till has said what it has, and the way to pay [id] is not
  /// there.
  bool isGone(String id) =>
      setup.problem == null &&
      !setup.paymentMethods.any((method) => method.id == id);

  /// The items that cannot be sold through the till yet. Its problem with an
  /// article that is gone counts only if the till has said what it has.
  Iterable<MenuItemDto> get withoutArticle {
    final known = {for (final article in setup.articles) article.id};
    return menu.categories
        .expand((category) => category.items)
        .where(
          (item) => switch (draft.articleIds[item.id]) {
            null => true,
            final id => setup.problem == null && !known.contains(id),
          },
        );
  }

  @override
  bool operator ==(Object other) =>
      other is FiscalSetupReady &&
      other.setup == setup &&
      other.menu == menu &&
      other.draft == draft &&
      other.isBusy == isBusy &&
      other.isUncertain == isUncertain;

  @override
  int get hashCode => Object.hash(setup, menu, draft, isBusy, isUncertain);

  FiscalSetupReady _with({
    FiscalSetupDto? setup,
    FiscalSettingsDto? draft,
    bool? isBusy,
    bool? isUncertain,
  }) => FiscalSetupReady(
    setup: setup ?? this.setup,
    menu: menu,
    draft: draft ?? this.draft,
    isBusy: isBusy ?? this.isBusy,
    isUncertain: isUncertain ?? this.isUncertain,
  );
}

/// Why a draft is gone.
final _otherSettings = ApiError(
  code: .conflict,
  message: 'Another admin has changed the settings.',
  fieldErrors: const {'settings': 'changed'},
);

/// Lets an admin set the till up. Nothing counts before [save].
class FiscalSetupCubit extends Cubit<FiscalSetupState> {
  /// Creates a cubit that has not loaded anything yet; call [load].
  ///
  /// It calls [onRefused] when the server no longer accepts the admin, whose
  /// session or confirmed password has then ended.
  FiscalSetupCubit(this._repository, {required this.onRefused})
    : super(const FiscalSetupLoading());

  final FiscalRepository _repository;

  /// Called when the server refuses the admin.
  final void Function() onRefused;

  /// Fetches everything, and forgets what is not saved.
  Future<void> load() async {
    if (isClosed) {
      return;
    }
    emit(const FiscalSetupLoading());
    final (setup, menu) = await (_repository.setup(), _repository.menu()).wait;
    if (!isClosed) {
      emit(switch ((setup, menu)) {
        (Ok(value: final setup), Ok(value: final menu)) => FiscalSetupReady(
          setup: setup,
          menu: menu,
          draft: setup.settings,
        ),
        (Err(:final error), _) ||
        (_, Err(:final error)) => FiscalSetupFailure(error),
      });
    }
    _checkRefused(setup.errorOrNull);
  }

  /// Turns the till on or off. It cannot be on before it has both ways to pay.
  void setOn({required bool isOn}) => _edit(
    (ready) => _copy(ready.draft, isOn: isOn && ready.hasPaymentMethods),
  );

  /// Chooses what the till calls cash.
  void setCash(String id) => _edit((ready) => _copy(ready.draft, cash: id));

  /// Chooses what the till calls a card.
  void setCard(String id) => _edit((ready) => _copy(ready.draft, card: id));

  /// Chooses what the till calls money that guests pay online, or nothing.
  void setOnline(String? id) =>
      _edit((ready) => _copy(ready.draft, online: () => id));

  /// Chooses the till's article for an item, or none.
  void setArticle(String itemId, String? articleId) => _edit(
    (ready) => _copy(
      ready.draft,
      articles: {
        for (final MapEntry(:key, :value) in ready.draft.articleIds.entries)
          if (key != itemId) key: value,
        itemId: ?articleId,
      },
    ),
  );

  /// Gives every item without an article the one with the same name in any
  /// language, unless there are several. Returns how many it has found.
  int matchByName() {
    final before = state;
    if (before is! FiscalSetupReady) {
      return 0;
    }
    final byName = <String, Set<String>>{};
    for (final TillEntryDto(:id, :name) in before.setup.articles) {
      byName.putIfAbsent(_plain(name), () => {}).add(id);
    }
    final found = {
      for (final item in before.withoutArticle)
        if ({
              for (final name in item.name.translations.values)
                ...?byName[_plain(name)],
            }
            case final ids when ids.length == 1)
          item.id: ids.single,
    };
    _edit(
      (ready) =>
          _copy(ready.draft, articles: {...ready.draft.articleIds, ...found}),
    );
    return found.length;
  }

  static String _plain(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Saves what the admin has changed. Returns why it failed, or `null`.
  ///
  /// If another admin was faster, their settings replace the draft.
  Future<ApiError?> save() => _whileBusy((ready) async {
    final FiscalSetupReady(:setup, :draft) = ready;
    final result = await _repository.save(
      SaveFiscalSettingsRequest(draft, before: setup.settings),
    );
    switch (result.errorOrNull) {
      case null:
        _show(
          ready._with(setup: setup.withSettings(draft), isUncertain: false),
        );
        return null;
      case final error when _isRefusal(error):
        _show(ready);
        return error;
      case final error:
        return await _compare(ready, error);
    }
  });

  /// Asks the till again what it has, and keeps what is not saved yet. Returns
  /// why it failed, or `null`.
  Future<ApiError?> askAgain() => _whileBusy((ready) => _compare(ready, null));

  /// Finds out what the server has now. After [saveError] it may have saved the
  /// draft all the same, and only its answer got lost.
  Future<ApiError?> _compare(
    FiscalSetupReady ready,
    ApiError? saveError,
  ) async {
    switch (await _repository.setup()) {
      case Err(:final error):
        _show(ready._with(isUncertain: ready.isUncertain || saveError != null));
        // After a conflict, only a new setup would explain what happened.
        final isConflict = saveError?.code == .conflict;
        return _isRefusal(error) || isConflict ? error : saveError ?? error;
      case Ok(value: final now):
        final isSame = now.settings == ready.setup.settings;
        _show(
          ready._with(
            setup: now,
            draft: isSame ? ready.draft : now.settings,
            // A slow server may still save it after this.
            isUncertain: isSame && saveError?.code == .networkError,
          ),
        );
        return now.settings == ready.draft
            ? null
            : !isSame && ready.isChanged
            ? _otherSettings
            : saveError;
    }
  }

  /// Runs [work], which has to show a state in the end, unless something runs
  /// already.
  Future<ApiError?> _whileBusy(
    Future<ApiError?> Function(FiscalSetupReady ready) work,
  ) async {
    final before = state;
    if (before is! FiscalSetupReady || before.isBusy) {
      return null;
    }
    emit(before._with(isBusy: true));
    final error = await work(before);
    _checkRefused(error);
    return error;
  }

  void _show(FiscalSetupReady ready) {
    if (!isClosed) {
      emit(ready);
    }
  }

  void _edit(FiscalSettingsDto Function(FiscalSetupReady ready) change) {
    if (state case final FiscalSetupReady ready when !ready.isBusy) {
      emit(ready._with(draft: change(ready)));
    }
  }

  static FiscalSettingsDto _copy(
    FiscalSettingsDto draft, {
    bool? isOn,
    String? cash,
    String? card,
    String? Function()? online,
    Map<String, String>? articles,
  }) => FiscalSettingsDto(
    isOn: isOn ?? draft.isOn,
    cashMethodId: cash ?? draft.cashMethodId,
    cardMethodId: card ?? draft.cardMethodId,
    onlineMethodId: online == null ? draft.onlineMethodId : online(),
    articleIds: articles ?? draft.articleIds,
  );

  void _checkRefused(ApiError? error) {
    if (_isRefusal(error)) {
      onRefused(); // Last, because it may close this cubit.
    }
  }

  static bool _isRefusal(ApiError? error) => switch (error?.code) {
    .unauthorized || .forbidden => true,
    _ => false,
  };
}
