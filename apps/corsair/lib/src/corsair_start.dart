import 'dart:async';

import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_lists/corsair_lists.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'corsair_app.dart';

/// What the server says before the app can open.
final class CorsairOpening._(
  final ApiClient _api,
  final ServerCards? _cards,
  final AppBranding? _branding,
) {
  /// Asks the server through [api], or takes what [storage] has from last time.
  static Future<CorsairOpening> load(ApiClient api, AppStorage storage) async {
    final (cards, branding) = await (
      ServerCards.load(api, storage),
      loadServerBranding(api, storage),
    ).wait;
    return CorsairOpening._(api, cards, branding);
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

  /// The answers for the first time.
  required final CorsairOpening opening,

  /// Makes a client for each next time, because the app closes its own.
  required final ApiClient Function() openApi,
  super.key,
}) extends StatefulWidget {
  @override
  State<CorsairStart> createState() => _CorsairStartState();
}

class _CorsairStartState extends State<CorsairStart> {
  late ApiClient _api = widget.opening._api;
  late final AppBranding _branding =
      widget.opening._branding ?? defaultCorsairBranding();

  /// `null` while the sign-in page is open.
  CorsairDependencies? _app;

  /// Where the app starts, or `null` for the address of the page.
  String? _location;

  /// From the invite link that opened the page, until it is used.
  String? _inviteCode;

  @override
  void initState() {
    super.initState();
    final address = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
    if (Uri.tryParse(address)?.pathSegments case ['invite', final code]) {
      _inviteCode = code;
    }
    if (widget.opening._cards case final cards?) {
      _app = _open(cards);
    }
  }

  @override
  void dispose() {
    if (_app == null) {
      _api.close();
    }
    super.dispose();
  }

  CorsairDependencies _open(ServerCards cards) => CorsairDependencies.live(
    widget.config,
    api: _api,
    cards: cards,
    storage: widget.storage,
    branding: _branding,
    onSignedOut: cards.isOnlyForPlayers ? _signedOut : null,
  );

  void _signedOut() {
    ServerCards.forget(widget.storage);
    if (mounted) {
      setState(() {
        _app = null;
        _api = widget.openApi();
        _location = CorsairRoutes.lobby;
        _inviteCode = null;
      });
    }
  }

  Future<void> _signedIn() async {
    final cards = await ServerCards.load(_api, widget.storage);
    if (!mounted) {
      return;
    }
    if (cards == null) {
      // The browser did not keep the session. The page starts over.
      _api.close();
      setState(() => _api = widget.openApi());
      return;
    }
    setState(() {
      if (_inviteCode != null) {
        _location = CorsairRoutes.profile;
        _inviteCode = null;
      }
      _app = _open(cards);
    });
  }

  @override
  Widget build(BuildContext context) => switch (_app) {
    final app? => CorsairApp(
      key: ObjectKey(app),
      dependencies: app,
      initialLocation: _location,
    ),
    null => _SignInFirst(
      key: ObjectKey(_api),
      api: _api,
      storage: widget.storage,
      branding: _branding,
      inviteCode: _inviteCode,
      onSignedIn: _signedIn,
    ),
  };
}

class const _SignInFirst({
  required final ApiClient api,
  required final AppStorage storage,
  required final AppBranding branding,
  required final String? inviteCode,
  required final Future<void> Function() onSignedIn,
  super.key,
}) extends StatefulWidget {
  @override
  State<_SignInFirst> createState() => _SignInFirstState();
}

class _SignInFirstState extends State<_SignInFirst> {
  late final _auth = PlayerAuthCubit(
    OfflineFallbackAuthRepository.keeping(
      widget.storage,
      remote: ApiPlayerAuthRepository(widget.api),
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
      // For the text fields. It leaves the address of the page alone, which the
      // app opens afterwards.
      still: Navigator(
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => RealmPage(
            child: BlocConsumer<PlayerAuthCubit, PlayerAuthState>(
              listenWhen: (_, state) => state is PlayerAuthSignedIn,
              listener: (_, _) => unawaited(widget.onSignedIn()),
              builder: (_, state) => state is PlayerAuthSignedOut
                  ? CorsairSignInScreen(
                      title: widget.branding.name,
                      inviteCode: widget.inviteCode,
                    )
                  : const Center(
                      child: RealmSpinner(
                        key: ValueKey('corsair_start_loading'),
                        semanticsLabel: 'Opening the game',
                      ),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
}
