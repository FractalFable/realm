part of '../corsair_app.dart';

/// Keeps what the player has on this device and in their account the same.
mixin _AppSync on _AppSession, _AppModes {
  late final AccountProgress? _progress =
      widget.dependencies.saves == null ||
          widget.dependencies.sessionStatus == null
      ? null
      : AccountProgress();
  AccountSync? _sync;
  String _lastPath = '';

  String get _path => _router.routerDelegate.currentConfiguration.uri.path;

  void _openSync() {
    final progress = _progress;
    final CorsairDependencies(:saves, :sessionStatus) = widget.dependencies;
    if (progress == null || saves == null || sessionStatus == null) {
      return;
    }
    _openPartsOf(_activeCatalog);
    sessionStatus.addListener(_syncNow);
    if (_modeStorage case final WatchedAppStorage storage) {
      storage.onChanged = (_) => _sync?.changed();
    }
    _cardPictures.addListener(_onPictureChanged);
    _router.routerDelegate.addListener(_onPathChanged);
  }

  /// The pictures of cards are files, and not in the storage.
  void _onPictureChanged() => _sync?.changed();

  /// Another set of cards has a learning path of its own.
  void _openPartsOf(CardCatalog catalog) {
    final CorsairDependencies(:saves, :sessionStatus) = widget.dependencies;
    if (_progress case final progress?) {
      _sync?.close();
      _sync = sessionStatus!.sync = AccountSync(
        remote: saves!,
        storage: _modeStorage,
        accountId: () => sessionStatus.accountId,
        shelves: [
          MatchLogShelf(_modeStorage),
          LookPictureShelf(_looks),
          CardPictureShelf(_cardPictures),
        ],
        parts: corsairSyncParts(_modeStorage, packId: learningPackOf(catalog)),
        onChanged: _onCame,
        isPlaying: () => CorsairRoutes.isTable(_path),
        onStatus: (status) => progress.status = status,
      );
    }
  }

  void _syncNow() => unawaited(_sync?.sync());

  /// Looks for what another device has done meanwhile before the player goes on
  /// with it, and gives the account what happened at a table.
  void _onPathChanged() {
    final before = _lastPath;
    final path = _lastPath = _path;
    if (path != before &&
        (CorsairRoutes.isTable(before) || CorsairRoutes.showsProgress(path))) {
      _syncNow();
    }
  }

  void _closeSync() {
    _router.routerDelegate.removeListener(_onPathChanged);
    _cardPictures.removeListener(_onPictureChanged);
    _sync?.close();
    if (_progress != null) {
      widget.dependencies.sessionStatus
        ?..removeListener(_syncNow)
        ..sync = null;
    }
    if (_modeStorage case final WatchedAppStorage storage) {
      storage.onChanged = null;
    }
    _progress?.dispose();
  }

  /// Shows what has come into the storage under [names], from the account or
  /// from those that waited.
  void _onCame(Set<String> names) {
    if (!mounted) {
      return;
    }
    bool has(String topic) =>
        names.any((name) => name == topic || name.startsWith('$topic.'));
    final old = <BlocBase<Object?>>[];
    setState(() {
      if (has('learning')) {
        old.add(_learningCubit);
        _learningCubit = _newLearningCubit(_activeCatalog);
      }
      if (has('voyage')) {
        old.add(_voyageCubit);
        _voyageCubit = _newVoyageCubit(_activeCatalog);
      }
      if (has('arena')) {
        old.add(_arenaCubit);
        _arenaCubit = _newArenaCubit(_activeCatalog);
      }
    });
    for (final cubit in old) {
      unawaited(cubit.close());
    }
    if (has('botTournament')) {
      _botTournamentCubit.refresh();
    }
    if (has('results') ||
        has('findings') ||
        has('replayFlags') ||
        names.any((name) => name.startsWith(MatchLogShelf.namePrefix))) {
      _restores.value++;
    }
    if (has('look')) {
      _looks.reload();
    }
    if (has('settings')) {
      _sharing?.refresh();
    }
    _progress?.hasCome();
  }

  Widget _withSync(Widget child) => switch (_progress) {
    final progress? => AccountProgressScope(progress: progress, child: child),
    null => child,
  };

  /// [page], below those of [runs] that wait. Both are built again when
  /// something comes from the account.
  Widget _withOthers(List<KeptRuns> runs, WidgetBuilder page) => Builder(
    builder: (context) {
      AccountProgressScope.maybeOf(context);
      return Column(
        children: [
          for (final kind in runs)
            WaitingRuns(
              runs: kind,
              catalog: _activeCatalog,
              onChanged: _onCame,
            ),
          Expanded(child: Builder(builder: page)),
        ],
      );
    },
  );
}
