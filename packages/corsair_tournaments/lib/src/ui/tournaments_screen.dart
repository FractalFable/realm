import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/tournaments_cubit.dart';
import '../cubit/tournaments_state.dart';
import 'create_tournament_dialog.dart';
import 'tournament_parts.dart';

/// Lets the player choose one of their decks. Returns its ID, or `null` if they
/// did not take one.
typedef TournamentDeckPicker = Future<String?> Function(BuildContext context);

/// Shows [builder] once there are tournaments, and until then why not.
class const TournamentsGate({
  /// Opens the page to sign in.
  required final VoidCallback onSignIn,
  required final Widget Function(BuildContext context, TournamentsReady state)
  builder,

  /// Opens the tournament against bots, which needs no server.
  final VoidCallback? onOpenBots,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      BlocBuilder<TournamentsCubit, TournamentsState>(
        builder: (context, state) => switch (state) {
          TournamentsLoading() => const Center(child: RealmSpinner()),
          TournamentsSignedOut() => TournamentMessage(
            name: 'corsair_tournaments_signed_out',
            text:
                'In a tournament, everybody plays several rounds against '
                'players with the same record. You need an account for that.',
            button: NamedButton(
              name: 'corsair_tournaments_sign_in',
              label: 'Sign In to Play Online',
              icon: RealmIcons.signIn,
              kind: RealmButton.new,
              onPressed: onSignIn,
            ),
            otherButton: _bots,
          ),
          TournamentsFailure(:final message) => TournamentMessage(
            name: 'corsair_tournaments_failure',
            text: message,
            button: NamedButton(
              name: 'corsair_tournaments_retry',
              label: 'Try Again',
              icon: RealmIcons.refresh,
              onPressed: () =>
                  unawaited(context.read<TournamentsCubit>().retry()),
            ),
            otherButton: _bots,
          ),
          final TournamentsReady state => builder(context, state),
        },
      );

  Widget? get _bots => switch (onOpenBots) {
    final onOpenBots? => _BotsButton(onOpenBots),
    null => null,
  };
}

class const _BotsButton(final VoidCallback onPressed) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => NamedButton(
    name: 'corsair_tournaments_bots',
    label: 'Play Against Bots',
    icon: RealmIcons.gameController,
    onPressed: onPressed,
  );
}

/// The tournaments on this server, and a way to open one.
class const TournamentsScreen({
  /// Opens the page of the tournament with this ID.
  required final ValueChanged<String> onOpen,
  required final TournamentDeckPicker pickDeck,
  required final VoidCallback onSignIn,
  required final VoidCallback onBack,

  /// Opens the tournament against bots.
  required final VoidCallback onOpenBots,
  super.key,
}) extends StatefulWidget {
  @override
  State<TournamentsScreen> createState() => _TournamentsScreenState();
}

class _TournamentsScreenState extends State<TournamentsScreen> {
  late final TournamentsCubit _cubit = context.read<TournamentsCubit>();

  @override
  void initState() {
    super.initState();
    _cubit.watch();
  }

  @override
  void dispose() {
    _cubit.unwatch();
    super.dispose();
  }

  Future<void> _create() async {
    final draft = await showCreateTournamentDialog(context);
    if (draft == null || !mounted) {
      return;
    }
    final deckId = draft.isPlaying ? await widget.pickDeck(context) : null;
    if (draft.isPlaying && deckId == null) {
      return;
    }
    final id = await _cubit.create(
      CreateTournamentRequest(
        name: draft.name,
        bracketSize: draft.bracketSize,
        deckId: deckId,
      ),
    );
    if (id != null && mounted) {
      widget.onOpen(id);
    }
  }

  @override
  Widget build(BuildContext context) => TournamentsGate(
    onSignIn: widget.onSignIn,
    onOpenBots: widget.onOpenBots,
    builder: (context, state) {
      final open = state.tournaments.where((entry) => entry.status.isOpen);
      final over = state.tournaments.where((entry) => !entry.status.isOpen);
      return SingleChildScrollView(
        padding: const .all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                Wrap(
                  alignment: .spaceBetween,
                  crossAxisAlignment: .center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: .min,
                      spacing: 4,
                      children: [
                        RealmIconButton(
                          key: const ValueKey('corsair_tournaments_back'),
                          tooltip: 'Back to the lobby',
                          onPressed: widget.onBack,
                          icon: const Icon(RealmIcons.arrowLeft),
                        ),
                        Flexible(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Tournaments',
                              style: context.texts.title,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        _BotsButton(widget.onOpenBots),
                        NamedButton(
                          name: 'corsair_tournaments_create',
                          label: 'New Tournament',
                          icon: RealmIcons.add,
                          kind: RealmButton.new,
                          onPressed: state.isBusy
                              ? null
                              : () => unawaited(_create()),
                        ),
                      ],
                    ),
                  ],
                ),
                if (state.problem case final problem?) ProblemTag(problem),
                if (open.isEmpty)
                  RealmCard(
                    key: const ValueKey('corsair_tournaments_empty'),
                    padding: const .all(16),
                    child: Text(
                      'No tournament is open now. Open one, and everybody on '
                      'this server can sign up. Two players are enough.',
                      style: context.texts.body,
                    ),
                  ),
                for (final entry in open)
                  _Entry(entry: entry, onOpen: widget.onOpen),
                if (over.isNotEmpty) ...[
                  Semantics(
                    header: true,
                    child: Text('Finished', style: context.texts.heading),
                  ),
                  for (final entry in over)
                    _Entry(entry: entry, onOpen: widget.onOpen),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Entry extends StatelessWidget {
  _Entry({required this.entry, required this.onOpen})
    : super(key: ValueKey('corsair_tournament_${entry.id}'));

  final TournamentSummaryDto entry;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'corsair_tournament_open',
    child: RealmCard(
      onPressed: () => onOpen(entry.id),
      padding: const .all(16),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              spacing: 6,
              children: [
                Text(entry.name, style: context.texts.name),
                Text(
                  [
                    counted(entry.playerCount, 'player'),
                    'hosted by ${entry.hostHandle}',
                    if (entry.winnerHandle case final winner?) 'won by $winner',
                  ].join(' · '),
                  style: context.texts.small,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusTag(status: entry.status),
                    if (entry.isMine)
                      const RealmTag(
                        tone: .brand,
                        icon: Icon(RealmIcons.user),
                        child: Text('You play'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Icon(RealmIcons.chevronRight, color: context.colors.inkSoft),
        ],
      ),
    ),
  );
}
