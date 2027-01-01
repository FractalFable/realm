part of '../corsair_app.dart';

/// What the player can learn from their own matches.
mixin _AppTraining on _AppSession {
  /// What the player looked at last, for when they come back from a moment.
  MomentFilter _momentFilter = everyMoment;

  Widget _trainingPage(BuildContext context) => ValueListenableBuilder(
    valueListenable: _restores,
    builder: (_, restores, _) => BlocProvider(
      // Others, after somebody has signed in or out, or with other cards.
      key: ValueKey((
        _accountIdOf(context.watch<PlayerAuthCubit>().state),
        restores,
        identityHashCode(_activeCatalog),
      )),
      create: (_) {
        final cubit = TrainingCubit(
          catalog: _activeCatalog,
          matches: _LoggedMatches(widget.dependencies.matchLogs),
          store: FindingsStore(_modeStorage),
          openReviewer: _openReviewer,
          filter: _momentFilter,
        );
        unawaited(cubit.look());
        return cubit;
      },
      child: BlocListener<TrainingCubit, TrainingState>(
        listener: (_, state) => _momentFilter = state.filter,
        child: TrainingScreen(
          catalog: _activeCatalog,
          art: leaderArtOf(_activeCatalog),
          onOpen: (moments, index) => _router.go(
            CorsairRoutes.trainingMoment,
            extra: (moments: moments, index: index),
          ),
          onBack: () => _router.go(CorsairRoutes.lobby),
        ),
      ),
    ),
  );

  /// One thread is enough for a single move.
  Widget _practicePage(BuildContext context, Practice practice) => PracticePage(
    key: ValueKey(practice.moments[practice.index].name),
    practice: practice,
    matches: _LoggedMatches(widget.dependencies.matchLogs),
    store: FindingsStore(_modeStorage),
    openReviewer: (catalog) => _openReviewer(catalog, threads: 1),
    // Instead of this one, so that the browser's way back leads to the list.
    onOpen: (next) => Router.neglect(
      context,
      () => _router.go(CorsairRoutes.trainingMoment, extra: next),
    ),
    onLeave: () => _leaveTable(CorsairRoutes.training),
    tableBuilder: (match, step) => TablePage(
      launch: TryLaunch(match: match, step: step),
      resolveDefaultDeck: _resolveActiveDeck,
      resolvePlayerHandle: _resolvePlayerHandle,
      storage: _modeStorage,
      onBack: () => _leaveTable(CorsairRoutes.training),
      exitLabel: 'Return to Your Weak Spots',
    ),
  );

  void _leaveTable(String to) {
    unawaited(_tableCubit.reset());
    _router.go(to);
  }

  static MoveReviewer _openReviewer(CardCatalog catalog, {int? threads}) {
    final reviews = MatchReviews(catalog, threads: threads);
    return (review: reviews.review, close: reviews.close);
  }
}

/// The matches with a log on this device.
class const _LoggedMatches(final MatchLogStore? _logs)
    implements PlayedMatches {
  @override
  List<PlayedResult> results() => _logs?.results() ?? const [];

  @override
  List<String> get ids => _logs?.ids ?? const [];

  @override
  MatchRecord? load(String id) => _logs?.load(id);
}
