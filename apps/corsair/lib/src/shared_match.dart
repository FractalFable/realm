import 'dart:async';

import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart' show Err, Ok;
import 'package:realm_ui/realm_ui.dart';

import 'settings_page.dart';

/// The table of a match that somebody else plays on their device. It has a cubit
/// of its own, because that match can have other cards than the app.
class const WatchedMatchScreen({
  required final String matchId,
  required final SharedMatchRepository repository,

  /// The cards of the app. Fixed once the table is open.
  required final CardCatalog catalog,
  required final AppStorage storage,
  required final VoidCallback onBack,
  super.key,
}) extends StatefulWidget {
  @override
  State<WatchedMatchScreen> createState() => _WatchedMatchScreenState();
}

class _WatchedMatchScreenState extends State<WatchedMatchScreen> {
  TableCubit? _table;
  Map<PlayerSeat, List<Treasure>> _treasures = const {};
  String? _problem;

  /// Runs while the table can still come at any moment.
  Timer? _patience;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final answer = await widget.repository.getSetup(widget.matchId);
    if (!mounted) return;
    switch (answer) {
      case Err(:final error):
        setState(() => _problem = error.message);
      case Ok(value: final setup):
        final table = TableCubit(
          catalog: widget.catalog.withMissing(setup.cards),
          onlineRepository: widget.repository.newWatchConnection(),
        );
        unawaited(table.joinOnlineMatch(matchId: widget.matchId));
        _patience = Timer(const Duration(seconds: 8), () => setState(() {}));
        setState(() {
          _treasures = {
            for (final MapEntry(:key, :value) in setup.treasures.entries)
              key: [
                for (final treasure in value)
                  treasure.picturedIn(widget.catalog),
              ],
          };
          _table = table;
        });
    }
  }

  @override
  void dispose() {
    _patience?.cancel();
    unawaited(_table?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_table) {
    final table? => BlocProvider.value(
      value: table,
      child: GameTableScreen(
        onBack: widget.onBack,
        treasures: _treasures,
        connectingMessage: _patience?.isActive ?? false
            ? 'Waiting for the table of the player...'
            : 'The device of the player has not answered yet. It may be asleep, or '
                  'the match is in the background. You see the match as soon '
                  'as it answers.',
        storage: widget.storage,
        onOpenSettings: (context) =>
            unawaited(showSettingsPage(context, catalog: table.catalog)),
        cardArtBuilder: (context, card, fallback) => CorsairCardArt(
          card: card,
          tint: CardArtTint.maybeOf(context),
          catalog: table.catalog,
          fallback: fallback,
        ),
      ),
    ),
    _ => RealmPage(
      child: Center(
        child: switch (_problem) {
          null => const RealmSpinner(semanticsLabel: 'Opening the match'),
          final problem => Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: .min,
              spacing: 16,
              children: [
                Text(problem, textAlign: .center),
                Semantics(
                  identifier: 'corsair_watched_match_back',
                  child: RealmButton(
                    key: const ValueKey('corsair_watched_match_back'),
                    onPressed: widget.onBack,
                    child: const Text('Return to Lobby'),
                  ),
                ),
              ],
            ),
          ),
        },
      ),
    ),
  };
}
