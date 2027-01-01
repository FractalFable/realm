import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_lobby/corsair_lobby.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Tells [store] when a deck of the player changes, so that a deck that is off
/// for the bot is still known when it moves to an account right after that.
class const BotDecksWatch({
  required final BotDeckStore store,
  required final CardCatalog catalog,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  static List<SavedDeckDto>? _decksIn(DeckBuilderState state) =>
      state is DeckBuilderReady ? state.decks : null;

  @override
  Widget build(BuildContext context) =>
      BlocListener<DeckBuilderCubit, DeckBuilderState>(
        listenWhen: (previous, next) =>
            !listEquals(_decksIn(previous), _decksIn(next)),
        listener: (_, state) {
          if (_decksIn(state) case final saved?) {
            store.offAmong(
              soloDecks(catalog: catalog, saved: saved, onlyLegal: false),
            );
          }
        },
        child: child,
      );
}
