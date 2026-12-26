import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_order_board/tavern_order_board.dart' show playChime;
import 'package:tavern_recipes/tavern_recipes.dart';
import 'package:tavern_tickets/tavern_tickets.dart';

import 'muted_sounds.dart';
import 'staff_texts.dart';

/// Where the display of [station] is, such as `/kitchen`.
String stationPath(PrepStation station) => '/${station.name}';

/// The display of the bar or of the kitchen, on the whole screen. It needs a
/// [TicketRepository], a [RecipeRepository], and [MutedSounds] above it.
class StationDisplay extends StatelessWidget {
  /// Creates the display of [station].
  const StationDisplay({
    required this.venueName,
    required this.station,
    super.key,
    this.onRing = playChime,
  });

  /// The name of the venue.
  final String venueName;

  /// Whose orders to show.
  final PrepStation station;

  /// Makes the sound.
  final void Function() onRing;

  @override
  Widget build(BuildContext context) {
    final muted = context.watch<MutedSounds>();
    return RealmPage(
      topBar: RealmTopBar(
        leading: Semantics(
          identifier: 'tavern_staff_back_button',
          child: RealmBackButton(
            key: const ValueKey('tavern_staff_back_button'),
            onPressed: () => context.go('/'),
          ),
        ),
        title: Text('$venueName — ${context.staffText('Staff')}'),
        bottom: const SignedInBar(),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: BlocProvider(
          create: (context) {
            // Answers can come after the person has signed out.
            final sessions = context.read<SessionCubit>();
            return TicketsCubit(
              context.read<TicketRepository>(),
              station: station,
              onNewTicket: () {
                if (!muted.state.contains(station.name)) {
                  onRing();
                }
              },
              onRefused: () => unawaited(sessions.refresh()),
            )..start();
          },
          child: TicketsScreen(
            isSoundOn: !muted.state.contains(station.name),
            onSoundChanged: (isOn) {
              muted.set(station.name, isOn: isOn);
              if (isOn) {
                onRing(); // So that the staff know how it sounds.
              }
            },
            onOpenRecipe: (line) =>
                unawaited(_openRecipe(context, line.itemId, line.name)),
          ),
        ),
      ),
    );
  }

  Future<void> _openRecipe(
    BuildContext context,
    String itemId,
    LocalizedText itemName,
  ) {
    // Answers can come after the person has signed out.
    final sessions = context.read<SessionCubit>();
    return readRecipesFor(
      context,
      itemId: itemId,
      itemName: itemName.resolve(
        View.of(context).platformDispatcher.locale.languageCode,
      ),
      repository: context.read<RecipeRepository>(),
      onRefused: () => unawaited(sessions.refresh()),
    );
  }
}
