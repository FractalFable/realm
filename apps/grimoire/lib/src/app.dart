import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:grimoire_assistant/grimoire_assistant.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:grimoire_protocol/grimoire_protocol.dart';
import 'package:grimoire_vault/grimoire_vault.dart';
import 'package:realm_a2ui/realm_a2ui.dart';
import 'package:realm_auth_ui/realm_auth_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import 'account_menu.dart';
import 'demo.dart';
import 'offline_auth.dart';
import 'workspace.dart';

/// Grimoire: people sign in, open their vault, and write notes. A server that
/// keeps no notes gets a demo instead.
class GrimoireApp extends StatefulWidget {
  /// Creates the app for the server that sent [bootstrap].
  const GrimoireApp({
    required this.bootstrap,
    required this.authRepository,
    required this.vaultRepository,
    required this.storage,
    required this.offlineStorage,
    super.key,
    this.openAi = DirectAiRepository.new,
    this.brightness,
  });

  /// The name of the app and what the server offers.
  final AppBootstrap bootstrap;

  /// Signs people in.
  final AuthRepository authRepository;

  /// Keeps their encrypted notes.
  final VaultRepository vaultRepository;

  /// Keeps what was not sent yet on this device.
  final DeviceStorage storage;

  /// Keeps their encrypted notes on this device too.
  final OfflineStorage offlineStorage;

  /// Asks the model that somebody has chosen in their settings.
  final AiRepository Function(PrivateSettings settings) openAi;

  /// Light or dark, or `null` to follow the device.
  final Brightness? brightness;

  @override
  State<GrimoireApp> createState() => _GrimoireAppState();
}

class _GrimoireAppState extends State<GrimoireApp> {
  late final LocalVaultStore _demoStore = createDemoStore();
  final _demoSettings = InMemoryPrivateSettings();
  late final _copy = OfflineCopy(widget.offlineStorage);
  late final _auth = OfflineAuthRepository(
    widget.authRepository,
    widget.storage,
    _copy,
  );

  late final GoRouter _router = GoRouter(
    // A mistyped address opens the app.
    onException: (_, _, router) => router.go('/'),
    routes: [
      GoRoute(path: '/', builder: (_, _) => _keepsNotes ? _notes() : _demo()),
      // The server prints the first link when it starts, and its owner asks it
      // for the second.
      if (_keepsNotes) ...[
        GoRoute(
          path: '/setup/:token',
          builder: (context, state) => SetupScreen(
            key: ValueKey(state.uri), // A new link starts with a clean form.
            token: state.pathParameters['token']!,
            onDone: () => context.go('/'),
          ),
        ),
        GoRoute(
          path: '/invite/:token',
          builder: (context, state) => InviteScreen(
            key: ValueKey(state.uri), // A new link starts with a clean form.
            token: state.pathParameters['token']!,
            onDone: () => context.go('/'),
          ),
        ),
      ],
    ],
  );

  bool get _keepsNotes =>
      widget.bootstrap.capabilities.supportsModule(notesModule);

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  Widget _demo() => Workspace(
    store: _demoStore,
    openAi: () => widget.openAi(_demoSettings),
    bootstrap: widget.bootstrap,
    banner: const DemoBanner(),
  );

  /// Nobody can sign in without a connection. After a while without use, the
  /// locked notes are all that has to be in the way then.
  Future<void> _skipSignIn(SessionCubit session) async {
    if (await _auth.needsNoSignIn() &&
        !session.isClosed &&
        session.state is SignedOut) {
      await session.load();
    }
  }

  Widget _notes() => BlocListener<SessionCubit, SessionState>(
    listenWhen: (_, now) => now is SignedOut && now.hasEnded,
    listener: (context, _) =>
        unawaited(_skipSignIn(context.read<SessionCubit>())),
    child: _signedInNotes(),
  );

  Widget _signedInNotes() => AuthGate(
    heading: Text(widget.bootstrap.branding.name, textAlign: .center),
    // The gate makes a new vault for the next person.
    child: BlocProvider(
      create: (context) {
        // Answers can come after the person has signed out.
        final session = context.read<SessionCubit>();
        final vault = VaultCubit(
          widget.vaultRepository,
          widget.storage,
          copy: _copy,
          onSignedOut: () => unawaited(session.refresh()),
        );
        unawaited(vault.load());
        return vault;
      },
      child: VaultGate(
        footer: const SignOutButton(),
        builder: (context, store, settings) {
          final vault = context.read<VaultCubit>();
          return Workspace(
            store: store,
            openAi: () => widget.openAi(settings),
            bootstrap: widget.bootstrap,
            onLock: () => unawaited(vault.lock()),
            actions: const [AccountMenu()],
          );
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final branding = widget.bootstrap.branding;
    return RepositoryProvider<AuthRepository>.value(
      value: _auth,
      child: BlocProvider(
        create: (_) {
          final session = SessionCubit(_auth);
          if (_keepsNotes) {
            unawaited(session.load());
          }
          return session;
        },
        child: RealmApp.router(
          title: branding.name,
          branding: branding,
          brightness: widget.brightness,
          localizationsDelegates: const [A2uiLocalizationsDelegate()],
          routerConfig: _router,
        ),
      ),
    );
  }
}
