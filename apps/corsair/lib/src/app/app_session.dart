part of '../corsair_app.dart';

/// What the whole app has: the cards that it plays with, and the state of each
/// feature. Each topic of the app adds what it does with that.
abstract class _AppSession extends State<CorsairApp> {
  late CardCatalog _activeCatalog =
      widget.dependencies.initialCatalog ?? buildDefaultCorsairCatalog();
  late final CatalogCubit _catalogCubit;
  late final PlayerAuthCubit _authCubit;
  late final LobbyCubit _lobbyCubit;
  late final CardListsCubit _cardListsCubit;
  late DeckBuilderCubit _deckBuilderCubit;
  late TableCubit _tableCubit;
  late MetaCubit _metaCubit;
  late DeckHelperCubit _deckHelperCubit;
  late LearningCubit _learningCubit;
  late VoyageCubit _voyageCubit;
  late ArenaCubit _arenaCubit;
  late BotTournamentCubit _botTournamentCubit;
  late OnlineArenaCubit _onlineArenaCubit;
  late final TournamentsCubit _tournamentsCubit;
  late final AppStorage _modeStorage =
      widget.dependencies.storage ?? MemoryAppStorage();
  late final GameSounds _sounds = GameSounds(_modeStorage);
  late final MusicPlayer? _music = MusicPlayer.open('corsair', _modeStorage);
  late final PlayerLooks _looks = PlayerLooks(_modeStorage);

  /// `null` without a server.
  late final MatchSharing? _sharing = switch (widget.dependencies) {
    CorsairDependencies(:final sharedMatches?, :final sessionStatus?) =>
      MatchSharing(
        _modeStorage,
        sharedMatches,
        session: sessionStatus,
        isSignedIn: () => sessionStatus.isSignedIn,
      ),
    _ => null,
  };
  late final CardPrintRepository _cardPrints =
      widget.dependencies.cardPrints ?? FakeCardPrints();
  late final MarketCubit _marketCubit = MarketCubit();
  late final CardPictures _cardPictures = CardPictures(
    widget.dependencies.cardPictures ?? MemoryCardPictureStore(),
    nameOf: (number) => _activeCatalog[number]?.name,
    storage: _modeStorage,
  );

  AppBranding get _branding =>
      widget.dependencies.branding ?? defaultCorsairBranding();

  List<DeckList> get _ownDecks => [
    if (_deckBuilderCubit.state case DeckBuilderReady(:final decks))
      for (final saved in decks) saved.toDeckList(),
  ];

  String? _accountIdOf(PlayerAuthState state) => switch (state) {
    PlayerAuthSignedIn(:final session) => session.accountId,
    PlayerAuthSignedOut() || PlayerAuthLoading() => null,
  };

  /// How often a backup came back. The win rates are read again then.
  final _restores = ValueNotifier(0);

  DeckList _resolveActiveDeck() {
    if (_deckBuilderCubit.state case final DeckBuilderReady ready) {
      if (ready.isLegal) {
        return ready.toDeckList();
      }
      for (final saved in ready.decks) {
        if (saved.isValid) {
          final candidate = saved.toDeckList();
          if (validateDeck(candidate, _activeCatalog).isEmpty) {
            return candidate;
          }
        }
      }
    }
    return starterDeckOf(_activeCatalog);
  }

  String _resolvePlayerHandle() => switch (_authCubit.state) {
    PlayerAuthSignedIn(:final profile) => profile.handle,
    PlayerAuthSignedOut() || PlayerAuthLoading() => 'You',
  };

  GoRouter get _router;
}
