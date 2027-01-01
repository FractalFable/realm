import 'package:meta/meta.dart';

import 'bot_style.dart';
import 'bot_thoughts.dart';
import 'card_catalog.dart';
import 'followed_match.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'planning_bot.dart';
import 'projector.dart';
import 'solo_bot.dart';

/// What a bot does next, and why.
@immutable
class const BotMove(
  final GameAction action, {

  /// For the private log. `null` for a bot that only follows rules.
  final BotThoughts? thoughts,
}) {
  /// Decodes what [toJson] wrote.
  factory BotMove.fromJson(Map<String, Object?> json) => BotMove(
    GameAction.fromJson((json['action']! as Map).cast()),
    thoughts: switch (json['thoughts']) {
      final Map<Object?, Object?> thoughts => BotThoughts.fromJson(
        thoughts.cast(),
      ),
      _ => null,
    },
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'action': action.toJson(),
    'thoughts': ?thoughts?.toJson(),
  };
}

/// How well a bot plays, and what it likes.
typedef BotKind = ({BotDifficulty difficulty, BotStyle style});

/// Plays for a bot in a match that goes on at the table. Where it thinks does
/// not matter to who asks.
abstract interface class BotThinker {
  /// What a bot of this [kind] does at [seat], which has to choose something
  /// after all actions of [record].
  Future<BotMove> decide(ReplayRecord record, PlayerSeat seat, BotKind kind);

  /// Stops what is still going on. Answers that are awaited fail or never come.
  void close();
}

/// Opens a [BotThinker] for matches with the cards of a catalog.
typedef OpenBotThinker = BotThinker Function(CardCatalog catalog);

/// Makes the same moves as a [SoloBot] at the table, unless it may think longer.
class MatchBot {
  /// Plays with the cards of [catalog].
  MatchBot(this.catalog, {this.effort = SoloBot.usualEffort});

  final CardCatalog catalog;

  /// How long it thinks about one decision.
  final PlanningEffort effort;
  late final _match = FollowedMatch(GameEngine(catalog, writesLog: false));
  (BotKind, SoloBot)? _bot;

  /// See [BotThinker.decide].
  BotMove decideIn(ReplayRecord record, PlayerSeat seat, BotKind kind) {
    final state = _match.after(record);
    final bot = switch (_bot) {
      (final last, final bot) when last == kind => bot,
      _ => SoloBot(
        catalog,
        difficulty: kind.difficulty,
        style: kind.style,
        effort: effort,
      ),
    };
    _bot = (kind, bot);
    final planned = bot.decide(state, seat);
    return BotMove(
      planned.action,
      thoughts: BotThoughts.of(catalog, state, planned),
    );
  }
}

/// Thinks on the thread that asks, which the app notices. For where there is no
/// other thread.
class LocalBotThinker implements BotThinker {
  /// Creates a [LocalBotThinker] for matches with the cards of [catalog].
  LocalBotThinker(CardCatalog catalog) : _bot = MatchBot(catalog);

  final MatchBot _bot;
  bool _isClosed = false;

  @override
  Future<BotMove> decide(ReplayRecord record, PlayerSeat seat, BotKind kind) =>
      // Only a timer lets a browser draw first.
      Future(() {
        if (_isClosed) throw StateError('This bot is closed.');
        return _bot.decideIn(record, seat, kind);
      });

  @override
  void close() => _isClosed = true;
}
