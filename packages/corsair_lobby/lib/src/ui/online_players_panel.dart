import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'lobby_panel.dart';

/// Says what [player] does now, as far as it is known.
String onlinePlayerActivity(OnlinePlayerDto player) =>
    switch ((player.place, player.opponentHandle)) {
      (.table, final opponent?) => 'Playing $opponent',
      (.table, null) => 'At an online table',
      (.lobby, _) => 'In the lobby',
      (.decks, _) => 'Working on a deck',
      (.cards, _) => 'Looking at cards',
      (.solo, _) => 'Playing solo',
      (.voyage, _) => 'On a Voyage',
      (.arena, _) => 'In the Arena',
      (.other, _) => 'Online',
    };

/// Everybody who has the app open, with what they do.
class const OnlinePlayersPanel({
  /// The player first.
  required final List<OnlinePlayerDto> players,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmCard(
    child: Padding(
      padding: const .all(16),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Wrap(
            alignment: .spaceBetween,
            crossAxisAlignment: .center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Semantics(
                header: true,
                child: Text('Online Now', style: context.texts.heading),
              ),
              RealmTag(
                key: const ValueKey('corsair_lobby_online_count'),
                tone: .good,
                child: Text(
                  players.length == 1
                      ? '1 player'
                      : '${players.length} players',
                ),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 8.0;
              final width = constraints.maxWidth;
              final least = MediaQuery.textScalerOf(context).scale(220);
              final columns = ((width + gap) / (least + gap)).floor().clamp(
                1,
                5,
              );
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final player in players)
                    SizedBox(
                      key: ValueKey('corsair_lobby_online_${player.accountId}'),
                      // Rounded down, or the last one may not fit.
                      width: ((width - gap * (columns - 1)) / columns)
                          .floorToDouble(),
                      child: _OnlinePlayer(player: player),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}

class const _OnlinePlayer({required final OnlinePlayerDto player})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return MergeSemantics(
      child: LobbyRow(
        child: Row(
          spacing: 10,
          children: [
            PlayerBadge(handle: player.handle),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                spacing: 2,
                children: [
                  Text(
                    player.isYou ? '${player.handle} (you)' : player.handle,
                    style: texts.name,
                    maxLines: 1,
                    overflow: .ellipsis,
                  ),
                  Text(
                    onlinePlayerActivity(player),
                    style: texts.small,
                    maxLines: 2,
                    overflow: .ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
