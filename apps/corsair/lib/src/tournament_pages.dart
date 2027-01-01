import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import 'leader_art.dart';
import 'routes.dart';

/// What the tournaments need to hear from the live connection of [lobby].
Stream<void> tournamentChanges(LobbyRepository lobby) =>
    lobby.liveSignals().where(
      (signal) => switch (signal) {
        LiveConnected() => true,
        LiveReceived(:final event) =>
          event.type == CorsairLiveEvents.tournamentsChanged,
        LiveLost() => false,
      },
    );

/// All tournaments.
class const TournamentsPage({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TournamentsScreen(
    onOpen: (id) => context.go(CorsairRoutes.tournament(id)),
    pickDeck: _pickDeck,
    onSignIn: () => context.go(CorsairRoutes.auth),
    onBack: () => context.go(CorsairRoutes.lobby),
    onOpenBots: () => context.go(CorsairRoutes.botTournament),
  );
}

/// The tournament against bots.
class const BotTournamentPage({
  required final String playerName,
  required final String? unfinishedGame,
  required final ValueChanged<BotTournamentGame> onPlay,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BotTournamentScreen(
    playerName: playerName,
    unfinishedGame: unfinishedGame,
    onPlay: onPlay,
    pickDeck: (context) async => (await _pickSavedDeck(context))?.toDeckList(),
    onBack: () => context.go(CorsairRoutes.tournaments),
  );
}

/// The tournament with [id].
class const TournamentPage({required final String id, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TournamentScreen(
    id: id,
    pickDeck: _pickDeck,
    onOpenMatch: (matchId) => context.go(CorsairRoutes.match(matchId)),
    onSignIn: () => context.go(CorsairRoutes.auth),
    onBack: () => context.go(CorsairRoutes.tournaments),
  );
}

/// Lets the player choose one of their finished decks.
Future<String?> _pickDeck(BuildContext context) async =>
    (await _pickSavedDeck(context))?.id;

Future<SavedDeckDto?> _pickSavedDeck(BuildContext context) async {
  final catalog = context.read<TableCubit>().catalog;
  final decks = [
    if (context.read<DeckBuilderCubit>().state case DeckBuilderReady(
      :final decks,
    ))
      for (final deck in decks)
        if (deck.isValid && validateDeck(deck.toDeckList(), catalog).isEmpty)
          deck,
  ];
  if (decks.isEmpty) {
    RealmToasts.of(context).show(
      'You need a finished deck for that. Build one on the page with your '
      'decks.',
    );
    return null;
  }
  return await showDeckPickerDialog(
    context,
    decks: decks,
    catalog: catalog,
    art: leaderArtOf(catalog),
  );
}

/// The table [child], below a notice when the next game of a tournament is due.
class const TableWithTournamentNotice({required final Widget child, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hasNotice = context.select<TournamentsCubit, bool>(
      (cubit) => switch (cubit.state) {
        TournamentsReady(:final dueGame) => dueGame != null,
        _ => false,
      },
    );
    final media = MediaQuery.of(context);
    // On a phone that lies on its side, the table needs all of the height.
    final isLow = media.size.height < 400;
    return Stack(
      fit: .expand,
      children: [
        Column(
          crossAxisAlignment: .stretch,
          children: [
            if (!isLow) _notice(context),
            Expanded(
              key: const ValueKey('table'),
              child: MediaQuery(
                // The notice keeps clear of the edge of the screen already.
                data: hasNotice && !isLow
                    ? media.removePadding(removeTop: true)
                    : media,
                child: child,
              ),
            ),
          ],
        ),
        if (isLow) Align(alignment: .topCenter, child: _notice(context)),
      ],
    );
  }

  Widget _notice(BuildContext context) => TournamentNotice(
    isAtTop: true,
    onOpen: (id) => context.go(CorsairRoutes.tournament(id)),
  );
}
