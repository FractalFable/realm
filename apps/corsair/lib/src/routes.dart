import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Hand-written typed route paths for the Corsair web app shell.
abstract final class CorsairRoutes {
  /// Root entry route, redirecting to [lobby].
  static const String root = '/';

  /// Multiplayer lobby, matchmaking, replays, and quick solo play.
  static const String lobby = '/lobby';

  /// Constructed deck builder and saved deck manager.
  static const String decks = '/decks';

  /// Looks for better cards for the deck that is open under [decks].
  static const String deckHelper = '/decks/helper';

  /// Searchable card catalog and runtime JSON pack importer.
  static const String catalog = '/catalog';

  /// Meta simulator, where decks play each other and improve.
  static const String meta = '/meta';

  /// The cards that the player owns, wants, and plans to buy.
  static const String cardLists = '/catalog/lists';

  /// Takes orders on Cardmarket off the wants lists there.
  static const String market = '/catalog/lists/orders';

  /// What the cards do, in numbers.
  static const String cardStatistics = '/catalog/statistics';

  /// How often the player won with each deck.
  static const String results = '/lobby/results';

  /// Which moves and matchups cost the player the most.
  static const String training = '/lobby/training';

  /// A moment of an old match that the player of [training] plays again.
  static const String trainingMoment = '/play/training';

  /// Offline match playmat against the built-in solo bot.
  static const String playSolo = '/play/solo';

  /// Single-player goldfish testing playmat.
  static const String playGoldfish = '/play/goldfish';

  /// A match in which the player has both sides.
  static const String playBothSides = '/play/both-sides';

  /// A match between two bots, to watch.
  static const String playWatch = '/play/watch';

  /// Learning path for new players.
  static const String learn = '/learn';

  /// The match of the open step of [learn].
  static const String learnMatch = '/learn/match';

  /// The arena, in which a player drafts a deck.
  static const String arena = '/arena';

  /// The arena against people.
  static const String arenaOnline = '/arena/online';

  /// The match that the player of [arena] is about to have.
  static const String arenaMatch = '/arena/match';

  /// The tournaments on the server.
  static const String tournaments = '/tournaments';

  /// Route pattern for one of [tournaments].
  static const String tournamentPattern = '/tournaments/:tournamentId';

  /// The tournament against bots.
  static const String botTournament = '/tournaments/bots';

  /// The game that the player of [botTournament] is about to have.
  static const String botTournamentGame = '/play/bot-tournament';

  /// Voyage, in which a deck grows from fight to fight.
  static const String voyage = '/voyage';

  /// The fight that the player of [voyage] is about to have.
  static const String voyageFight = '/voyage/fight';

  /// Route pattern for an authoritative online match session.
  static const String matchPattern = '/match/:matchId';

  /// Deterministic match replay viewer.
  static const String replay = '/replay';

  /// Sign-in and optional self-registration screen.
  static const String auth = '/auth';

  /// Route pattern for creating an account with an invite. `corsair_server
  /// invite` prints links to it.
  static const String invitePattern = '/invite/:code';

  /// Route pattern for choosing a new password. `corsair_server
  /// reset-password` prints links to it.
  static const String resetPattern = '/reset/:token';

  /// Signed-in player profile, ratings, and account controls.
  static const String profile = '/profile';

  /// What others hear of a player who is at [path].
  static PlayerPlace placeOf(String path) {
    bool isIn(String base) => path == base || path.startsWith('$base/');
    return switch (path) {
      _ when isIn(lobby) => .lobby,
      _ when isIn(decks) => .decks,
      _ when isIn(catalog) => .cards,
      _ when isIn('/match') => .table,
      _ when isIn(voyage) => .voyage,
      _ when isIn(arena) => .arena,
      _ when isIn('/play') || isIn(learnMatch) => .solo,
      _ => .other,
    };
  }

  /// Whether a match is open at [path], which nothing may change meanwhile.
  static bool isTable(String path) =>
      path.startsWith('/play/') ||
      path.startsWith('/match/') ||
      const {learnMatch, voyageFight, arenaMatch}.contains(path);

  /// Whether the page at [path] shows something that the player can have done on
  /// another device.
  static bool showsProgress(String path) => const {
    lobby,
    results,
    training,
    learn,
    arena,
    voyage,
    botTournament,
  }.contains(path);

  /// Whether the page at [path] looks the same after the app was closed. That is
  /// no table, no form, and nothing that is still being worked out.
  static bool canOpenAgain(String path) =>
      const {
        lobby,
        results,
        training,
        decks,
        catalog,
        cardLists,
        cardStatistics,
        learn,
        arena,
        arenaOnline,
        voyage,
        profile,
        tournaments,
      }.contains(path) ||
      path.startsWith('$tournaments/');

  /// The page of the tournament with [id].
  static String tournament(String id) =>
      '$tournaments/${Uri.encodeComponent(id)}';

  /// Builds the concrete path for online match [matchId].
  static String match(String matchId) =>
      '/match/${Uri.encodeComponent(matchId)}';
}

const _inviteBase = '/invite/';
const _resetBase = '/reset/';

/// Top-level navigation destinations displayed in the adaptive app shell.
enum CorsairTab {
  /// Lobby, matchmaking, replays, and quick solo play.
  lobby(
    key: 'lobby',
    label: 'Lobby',
    icon: RealmIcons.gameController,
    selectedIcon: RealmIcons.gameControllerFilled,
  ),

  /// Deck builder and saved deck management.
  decks(
    key: 'decks',
    label: 'Decks',
    icon: RealmIcons.cards,
    selectedIcon: RealmIcons.cards,
  ),

  /// Meta simulator.
  meta(
    key: 'meta',
    label: 'Meta',
    icon: RealmIcons.chartBar,
    selectedIcon: RealmIcons.chartBarFilled,
  ),

  /// Card catalog and runtime JSON pack import.
  catalog(
    key: 'catalog',
    label: 'Catalog',
    icon: RealmIcons.bookOpen,
    selectedIcon: RealmIcons.bookOpenFilled,
  ),

  /// Player sign-in and profile.
  account(
    key: 'account',
    label: 'Account',
    icon: RealmIcons.user,
    selectedIcon: RealmIcons.userFilled,
  );

  const CorsairTab({
    required this.key,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  /// Stable key suffix used for widget keys and semantic identifiers.
  final String key;

  /// Human-readable navigation label.
  final String label;

  /// Unselected destination icon.
  final IconData icon;

  /// Selected destination icon.
  final IconData selectedIcon;

  /// Resolves the active [CorsairTab] for a `go_router` [location].
  static CorsairTab fromLocation(String location) {
    if (location.startsWith(CorsairRoutes.decks)) {
      return .decks;
    }
    if (location.startsWith(CorsairRoutes.meta)) {
      return .meta;
    }
    if (location.startsWith(CorsairRoutes.catalog)) {
      return .catalog;
    }
    if (location.startsWith(CorsairRoutes.auth) ||
        location.startsWith(_inviteBase) ||
        location.startsWith(_resetBase) ||
        location.startsWith(CorsairRoutes.profile)) {
      return .account;
    }
    return .lobby;
  }
}

/// Optional launch configuration passed to [CorsairRoutes.playSolo].
@immutable
final class const SoloMatchLaunchArgs({
  final DeckList? playerDeck,
  final DeckList? opponentDeck,
  final BotDifficulty difficulty = .planning,
  final BotStyle style = .balanced,
});
