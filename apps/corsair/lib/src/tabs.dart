import 'dart:async';

import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import 'leader_art.dart';
import 'sync_views.dart';

/// What people play who have no deck of their own. A pack that somebody opened
/// alone may have none for them, and then the table says so.
DeckList starterDeckOf(CardCatalog catalog) =>
    catalog.starterDecks.firstOrNull?.deck ?? buildStarterDeck(.red);

/// The lobby with what the device has: decks, matches to go on with, and played
/// ones.
class LobbyTab extends StatefulWidget {
  const LobbyTab({
    required this.storage,
    required this.onPlaySolo,
    required this.onPlaySoloWithSetup,
    required this.onPlayGoldfish,
    required this.onContinueSolo,
    required this.onContinueGoldfish,
    required this.onPlayBothSides,
    required this.onContinueBothSides,
    required this.isServerGone,
    required this.onReconnect,
    required this.onOpenMatch,
    required this.onOpenReplay,
    required this.onReviewMatch,
    required this.onOpenResults,
    required this.onTrain,
    required this.onOpenTournaments,
    required this.onOpenDeckBuilder,
    required this.onOpenSignIn,
    required this.soloModes,
    super.key,
  });

  final List<SoloMode> soloModes;
  final AppStorage storage;
  final void Function({DeckList? deck}) onPlaySolo;
  final void Function({
    required DeckList opponentDeck,
    required BotDifficulty difficulty,
    required BotStyle style,
    DeckList? deck,
  })
  onPlaySoloWithSetup;
  final void Function({DeckList? deck}) onPlayGoldfish;
  final VoidCallback onContinueSolo;
  final VoidCallback onContinueGoldfish;
  final VoidCallback onPlayBothSides;
  final VoidCallback onContinueBothSides;
  final bool Function() isServerGone;
  final Future<void> Function() onReconnect;
  final void Function(String matchId) onOpenMatch;
  final void Function(MatchReplayResponse replay) onOpenReplay;
  final void Function(MatchRecord match) onReviewMatch;
  final VoidCallback onOpenResults;
  final VoidCallback onTrain;
  final VoidCallback onOpenTournaments;
  final VoidCallback onOpenDeckBuilder;
  final VoidCallback onOpenSignIn;

  @override
  State<LobbyTab> createState() => _LobbyTabState();
}

class _LobbyTabState extends State<LobbyTab> {
  bool _hasSolo = false;
  bool _hasGoldfish = false;
  bool _hasBothSides = false;
  bool _hasPlayed = false;

  /// Runs again when the cards change, a table closes, somebody signs out, or
  /// something comes from the account, which can all change the kept matches.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.watch<PlayerAuthCubit>();
    AccountProgressScope.maybeOf(context);
    final table = context.watch<TableCubit>();
    _hasSolo = table.canResumeLocalMatch(.soloBot);
    _hasGoldfish = table.canResumeLocalMatch(.goldfish);
    _hasBothSides = table.canResumeLocalMatch(.bothSides);
    _hasPlayed = table.matchLogIds.isNotEmpty;
  }

  Future<void> _reviewMatches() async {
    final match = await showPlayedMatchesDialog(
      context,
      cubit: context.read<TableCubit>(),
    );
    if (match != null && mounted) {
      widget.onReviewMatch(match);
    }
  }

  Future<void> _openSoloSetup(DeckList? deck) async {
    final catalog = context.read<TableCubit>().catalog;
    final decks = switch (context.read<DeckBuilderCubit>().state) {
      DeckBuilderReady(:final decks) => decks,
      DeckBuilderLoading() || DeckBuilderFailure() => const <SavedDeckDto>[],
    };
    final draft = await showSoloSetupDialog(
      context,
      catalog: catalog,
      ownDecks: [for (final saved in decks) _cardsOf(saved)],
      art: leaderArtOf(catalog),
    );
    if (draft == null || !mounted) {
      return;
    }
    widget.onPlaySoloWithSetup(
      opponentDeck: draft.opponentDeck,
      difficulty: draft.difficulty,
      style: draft.style,
      deck: deck,
    );
  }

  Future<void> _chooseBotDecks() {
    final catalog = context.read<TableCubit>().catalog;
    final (saved, hasOwnDecks) = switch (context
        .read<DeckBuilderCubit>()
        .state) {
      DeckBuilderReady(:final decks) => (decks, true),
      DeckBuilderLoading() ||
      DeckBuilderFailure() => (const <SavedDeckDto>[], false),
    };
    return showBotDecksDialog(
      context,
      decks: soloDecks(catalog: catalog, saved: saved),
      store: BotDeckStore(widget.storage),
      catalog: catalog,
      hasOwnDecks: hasOwnDecks,
      art: leaderArtOf(catalog),
    );
  }

  /// The cards of [saved], or the starter deck that the lobby then promises.
  DeckList _cardsOf(SavedDeckDto? saved) => saved == null
      ? starterDeckOf(context.read<TableCubit>().catalog)
      : saved.toDeckList();

  @override
  Widget build(BuildContext context) {
    final deckState = context.watch<DeckBuilderCubit>().state;
    final authState = context.watch<PlayerAuthCubit>().state;
    final availableDecks = switch (deckState) {
      DeckBuilderReady(:final decks) => decks,
      DeckBuilderLoading() || DeckBuilderFailure() => const <SavedDeckDto>[],
    };
    final catalog = context.watch<TableCubit>().catalog;

    return CorsairLobbyScreen(
      art: leaderArtOf(catalog),
      availableDecks: availableDecks,
      catalog: catalog,
      access: switch (authState) {
        PlayerAuthLoading() => .checking,
        PlayerAuthSignedOut() when widget.isServerGone() => .offline,
        PlayerAuthSignedOut() => .signedOut,
        PlayerAuthSignedIn() => .signedIn,
      },
      onOpenMatch: widget.onOpenMatch,
      onOpenReplay: widget.onOpenReplay,
      onOpenDeckBuilder: widget.onOpenDeckBuilder,
      onOpenSignIn: widget.onOpenSignIn,
      onReconnect: widget.onReconnect,
      onPlaySolo: (deck) => widget.onPlaySolo(deck: _cardsOf(deck)),
      onSoloSetup: (deck) => unawaited(_openSoloSetup(_cardsOf(deck))),
      onChooseBotDecks: () => unawaited(_chooseBotDecks()),
      onPlayGoldfish: (deck) => widget.onPlayGoldfish(deck: _cardsOf(deck)),
      onContinueSolo: _hasSolo ? widget.onContinueSolo : null,
      onContinueGoldfish: _hasGoldfish ? widget.onContinueGoldfish : null,
      onReviewMatches: _hasPlayed ? () => unawaited(_reviewMatches()) : null,
      onOpenResults: _hasPlayed || authState is PlayerAuthSignedIn
          ? widget.onOpenResults
          : null,
      onOpenTournaments: widget.onOpenTournaments,
      soloModes: [
        ...widget.soloModes,
        if (_hasBothSides)
          SoloMode(
            name: 'continue_both_sides',
            scene: .mirror,
            label: 'Continue Both Sides',
            hint: 'Go on where you left the table.',
            onOpen: widget.onContinueBothSides,
          ),
        SoloMode(
          name: 'both_sides',
          scene: .mirror,
          label: _hasBothSides ? 'New Both Sides' : 'Play Both Sides',
          hint: _hasBothSides
              ? 'A new match replaces the unfinished one.'
              : 'Pick two decks and play against yourself.',
          onOpen: widget.onPlayBothSides,
        ),
        if (_hasPlayed)
          SoloMode(
            name: 'training',
            scene: .lighthouse,
            label: 'Your Weak Spots',
            hint: 'See what cost you the most, and play those moments again.',
            onOpen: widget.onTrain,
          ),
      ],
    );
  }
}

/// The profile, or the page to sign in.
class AccountTab extends StatelessWidget {
  const AccountTab({
    required this.title,
    required this.onContinueSolo,
    this.inviteCode,
    super.key,
  });

  final String title;
  final VoidCallback onContinueSolo;
  final String? inviteCode;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<PlayerAuthCubit, PlayerAuthState>(
        builder: (context, state) => switch (state) {
          PlayerAuthLoading() => const Center(
            child: RealmSpinner(
              key: ValueKey('corsair_account_loading'),
              semanticsLabel: 'Checking player session',
            ),
          ),
          PlayerAuthSignedIn() => CorsairProfileScreen(
            confirmSignOut: () => confirmLeavingDeck(context),
          ),
          PlayerAuthSignedOut() => CorsairSignInScreen(
            key: ValueKey(inviteCode),
            inviteCode: inviteCode,
            title: title,
            onContinueSolo: onContinueSolo,
          ),
        },
      );
}
