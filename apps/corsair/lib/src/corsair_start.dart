import 'dart:async';

import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'corsair_app.dart';
import 'updates/app_updates.dart';

/// What the server says before the app can open.
final class CorsairOpening._(
  final ApiClient _api,
  final ServerCards? _cards,
  final AppBranding? _branding, {

  /// Whether the cards of the server need a newer version of the app.
  required final bool _isTooOld,
}) {
  /// Asks the server through [api], or takes what [storage] and [texts] have
  /// from last time.
  static Future<CorsairOpening> load(
    ApiClient api,
    AppStorage storage,
    LongTexts texts,
  ) async {
    final ((cards, isTooOld), branding) = await (
      _loadCards(api, texts),
      loadServerBranding(api, storage),
    ).wait;
    return CorsairOpening._(api, cards, branding, isTooOld: isTooOld);
  }
}

/// The cards of the server, and whether this version cannot read them.
Future<(ServerCards?, bool)> _loadCards(ApiClient api, LongTexts texts) async {
  try {
    return (await ServerCards.load(api, texts), false);
    // Whatever a newer server sends that this version does not know.
    // ignore: avoid_catches_without_on_clauses
  } catch (_) {
    return (null, true);
  }
}

/// Opens the [CorsairApp].
///
/// If the server shows its cards only to players, the sign-in page comes first,
/// and again after signing out. The app opens anew each time, because a table
/// that is open cannot change cards.
class const CorsairStart({
  required final ClientEndpointConfig config,
  required final AppStorage storage,

  /// Where the cards of the server are.
  required final LongTexts texts,
  required final ServerSession session,

  /// The answers for the first time.
  required final CorsairOpening opening,

  /// Makes a client for each next time, because the app closes its own.
  required final ApiClient Function() openApi,
  super.key,
}) extends StatefulWidget {
  @override
  State<CorsairStart> createState() => _CorsairStartState();
}

class _CorsairStartState extends State<CorsairStart>
    with WidgetsBindingObserver {
  late ApiClient _api = widget.opening._api;
  late final AppBranding _branding =
      widget.opening._branding ?? defaultCorsairBranding();

  /// Whether only a newer version can go on.
  late bool _isTooOld = widget.opening._isTooOld;

  /// `null` while the sign-in page is open.
  CorsairDependencies? _app;

  /// Where the app starts, or `null` for the address of the page.
  String? _location;

  /// From the invite link that opened the page, until it is used.
  String? _inviteCode;

  /// From the link for a new password that opened the page, until it is used.
  String? _resetToken;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _readLink(
      Uri.tryParse(WidgetsBinding.instance.platformDispatcher.defaultRouteName),
    );
    if (widget.opening._cards case final cards?) {
      _app = _open(cards);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tellUpdates();
  }

  /// Each client has its own cards to compare.
  void _tellUpdates() {
    final cards = _cards;
    AppUpdatesScope.maybeOf(context)?.getCards = cards == null
        ? null
        : () => cards.getChanges(widget.texts);
  }

  void _readLink(Uri? address) {
    final link = address?.pathSegments;
    _inviteCode = switch (link) {
      ['invite', final code] => code,
      _ => null,
    };
    _resetToken = switch (link) {
      ['reset', final token] => token,
      _ => null,
    };
  }

  /// While the sign-in page is open, there is no router that sees an invite
  /// link, or another address, that somebody opens in the same tab.
  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async {
    if (_app != null) {
      return false;
    }
    setState(() {
      _readLink(routeInformation.uri);
      _location = '${routeInformation.uri}';
    });
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_app == null) {
      _api.close();
    }
    super.dispose();
  }

  /// Those that [_app] was opened with.
  ServerCards? _cards;

  CorsairDependencies _open(ServerCards cards) {
    _cards = cards;
    return CorsairDependencies.live(
      widget.config,
      api: _api,
      session: widget.session,
      cards: cards,
      storage: widget.storage,
      branding: _branding,
      onSignedOut: cards.isOnlyForPlayers ? _signedOut : null,
    );
  }

  void _signedOut() {
    if (_cards case final cards?) {
      unawaited(cards.forget(widget.texts));
    }
    if (mounted) {
      setState(() {
        _app = null;
        _cards = null;
        _api = widget.openApi();
        _location = CorsairRoutes.lobby;
        _readLink(null);
      });
      _tellUpdates();
    }
  }

  /// Goes on without the link for a new password.
  void _leaveReset() {
    if (mounted) {
      setState(() {
        _resetToken = null;
        _location = CorsairRoutes.profile;
      });
    }
  }

  /// Opens the app. Returns whether the server has said which cards it has.
  Future<bool> _signedIn() async {
    final (cards, isTooOld) = await _loadCards(_api, widget.texts);
    if (!mounted) {
      return true;
    }
    if (isTooOld) {
      setState(() => _isTooOld = true);
      return true;
    }
    if (cards == null) {
      _isTooOld = false;
      // The browser did not keep the session. The page starts over.
      _api.close();
      setState(() => _api = widget.openApi());
      return true;
    }
    if (!cards.isKnown) {
      return false;
    }
    setState(() {
      if (_inviteCode != null || _resetToken != null) {
        _location = CorsairRoutes.profile;
        _readLink(null);
      }
      _isTooOld = false;
      _app = _open(cards);
    });
    _tellUpdates();
    return true;
  }

  @override
  Widget build(BuildContext context) => switch (_app) {
    final app? => CardPictureHeaders(
      headersFor: widget.session.headersFor,
      child: CorsairApp(
        key: ObjectKey(app),
        dependencies: app,
        initialLocation: _location,
      ),
    ),
    null when _isTooOld => _TooOld(branding: _branding, onRetry: _signedIn),
    // It never starts again while somebody signs in.
    null => UpdateWatch(
      mayRestart: () => false,
      child: _SignInFirst(
        key: ObjectKey(_api),
        api: _api,
        storage: widget.storage,
        branding: _branding,
        inviteCode: _inviteCode,
        resetToken: _resetToken,
        onResetDone: _leaveReset,
        onSignedIn: _signedIn,
      ),
    ),
  };
}

class const _SignInFirst({
  required final ApiClient api,
  required final AppStorage storage,
  required final AppBranding branding,
  required final String? inviteCode,
  required final String? resetToken,
  required final VoidCallback onResetDone,

  /// Returns whether it worked.
  required final Future<bool> Function() onSignedIn,
  super.key,
}) extends StatefulWidget {
  @override
  State<_SignInFirst> createState() => _SignInFirstState();
}

class _SignInFirstState extends State<_SignInFirst> {
  /// Whether the cards did not come after signing in.
  bool _hasFailed = false;

  late final _auth = PlayerAuthCubit(
    OfflineFallbackAuthRepository.keeping(
      widget.storage,
      remote: ApiPlayerAuthRepository(widget.api),
      accountDecks: AccountDeckCopy(widget.storage),
      cardLists: SyncedCardListRepository(
        remote: ApiCardLists(widget.api),
        storage: widget.storage,
        accountId: () => null,
      ),
    ),
  );

  @override
  void initState() {
    super.initState();
    unawaited(_auth.bootstrap());
  }

  Future<void> _open() async {
    setState(() => _hasFailed = false);
    final hasOpened = await widget.onSignedIn();
    if (mounted && !hasOpened) {
      setState(() => _hasFailed = true);
    }
  }

  @override
  void dispose() {
    unawaited(_auth.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => BlocProvider.value(
    value: _auth,
    child: RealmApp.still(
      title: widget.branding.name,
      branding: widget.branding,
      finish: .ink,
      // For the text fields. It leaves the address of the page alone, which the
      // app opens afterwards. It gets its page anew when that changes.
      still: Navigator(
        pages: [
          _StillPage(
            child: RealmPage(
              child: BlocConsumer<PlayerAuthCubit, PlayerAuthState>(
                listenWhen: (_, state) => state is PlayerAuthSignedIn,
                listener: (_, _) => unawaited(_open()),
                builder: (_, state) => switch (state) {
                  _ when widget.resetToken != null =>
                    CorsairResetPasswordScreen(
                      key: ValueKey(widget.resetToken),
                      token: widget.resetToken!,
                      onDone: widget.onResetDone,
                    ),
                  PlayerAuthSignedOut() => CorsairSignInScreen(
                    key: ValueKey(widget.inviteCode),
                    title: widget.branding.name,
                    inviteCode: widget.inviteCode,
                  ),
                  _ when _hasFailed => _NoCards(onRetry: _open),
                  _ => const Center(
                    child: RealmSpinner(
                      key: ValueKey('corsair_start_loading'),
                      semanticsLabel: 'Opening the game',
                    ),
                  ),
                },
              ),
            ),
          ),
        ],
        onDidRemovePage: (_) {},
      ),
    ),
  );
}

class const _StillPage({required final Widget child}) extends Page<void> {
  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder(
    settings: this,
    pageBuilder: (context, _, _) =>
        (ModalRoute.settingsOf(context)! as _StillPage).child,
  );
}

/// Gets the version that the cards of the server need, and starts the app again.
class const _TooOld({
  required final AppBranding branding,

  /// Asks the server for its cards again.
  required final Future<void> Function() onRetry,
}) extends StatefulWidget {
  @override
  State<_TooOld> createState() => _TooOldState();
}

class _TooOldState extends State<_TooOld> {
  bool _isLooking = false;
  bool _hasLooked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasLooked) {
      _hasLooked = true;
      unawaited(_look());
    }
  }

  Future<void> _look({bool asksServer = false}) async {
    final updates = AppUpdatesScope.maybeOf(context);
    setState(() => _isLooking = true);
    await updates?.check();
    if (updates != null && updates.isReady && updates.mayRestartUnasked) {
      await updates.restart();
      return;
    }
    if (asksServer && mounted) {
      await widget.onRetry();
    }
    if (mounted) {
      setState(() => _isLooking = false);
    }
  }

  /// What to do about it: the new version, if it waits for a tap, or another
  /// look for it.
  List<Widget> _choices(AppUpdates? updates) =>
      updates != null && updates.isReady
      ? [
          const Text(
            'The server has cards that need the new version of the app. It is '
            'ready.',
            textAlign: .center,
          ),
          RealmButton(
            key: const ValueKey('corsair_too_old_update'),
            onPressed: () => unawaited(updates.restart()),
            child: const Text('Update Now'),
          ),
        ]
      : [
          const Text(
            'The server has cards that this version of the app does '
            'not know, and there is no newer version here yet.',
            textAlign: .center,
          ),
          RealmButton(
            key: const ValueKey('corsair_too_old_retry'),
            onPressed: () => unawaited(_look(asksServer: true)),
            child: const Text('Try again'),
          ),
        ];

  @override
  Widget build(BuildContext context) => RealmApp.still(
    title: widget.branding.name,
    branding: widget.branding,
    finish: .ink,
    still: RealmPage(
      key: const ValueKey('corsair_too_old'),
      child: Center(
        child: Padding(
          padding: const .all(24),
          child: Column(
            mainAxisSize: .min,
            spacing: 16,
            children: _isLooking
                ? const [
                    RealmSpinner(semanticsLabel: 'Getting the new version'),
                    Text('Getting the new version.', textAlign: .center),
                  ]
                : _choices(AppUpdatesScope.maybeOf(context)),
          ),
        ),
      ),
    ),
  );
}

class const _NoCards({required final VoidCallback onRetry})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const .all(24),
      child: Column(
        mainAxisSize: .min,
        spacing: 16,
        children: [
          const Text(
            'The cards did not arrive. Check your connection.',
            textAlign: .center,
          ),
          RealmButton(
            key: const ValueKey('corsair_start_retry'),
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}
