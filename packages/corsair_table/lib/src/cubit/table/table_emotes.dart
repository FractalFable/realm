part of '../table_cubit.dart';

/// Reactions of the players to each other.
mixin _Emotes on _TableSession {
  /// Sends [emote] to the opponent, unless the last one was only just now. The
  /// bot answers some of them.
  Future<void> sendEmote(MatchEmote emote) async {
    final current = state;
    if (current is! TableActive ||
        !current.hasReactions ||
        current.reconnecting ||
        current.emoteCoolingDown) {
      return;
    }
    if (current.mode == .soloBot) {
      _startEmoteCooldown();
      final bot = _localSeat.opponent;
      _showEmote(_localSeat, emote);
      _botEmoteTimer?.cancel();
      if (_botAnswerTo(emote) case final answer?) {
        _botEmoteTimer = Timer(botEmoteDelay, () => _showEmote(bot, answer));
      }
      return;
    }
    final repository = _onlineRepository;
    if (repository == null) return;
    final generation = _reconnectGeneration;
    _startEmoteCooldown();
    try {
      await repository.send(SendEmoteMessage(emote: emote));
      // Repository implementations may throw platform-specific transport errors.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      if (isClosed || generation != _reconnectGeneration) return;
      _emoteCooldownTimer?.cancel();
      if (state case final TableActive table when table.mode == .online) {
        emit(
          table.copyWith(
            emoteCoolingDown: false,
            errorBanner: 'Your reaction was not sent: $error',
            isErrorBrief: true,
          ),
        );
      }
    }
  }

  static MatchEmote? _botAnswerTo(MatchEmote emote) => switch (emote) {
    .hello || .goodLuck || .gg => emote,
    .nicePlay || .wellPlayed => .thanks,
    .thanks || .wow || .thinking || .oops => null,
  };

  void _startEmoteCooldown() {
    if (state case final TableActive table) {
      emit(table.copyWith(emoteCoolingDown: true));
    }
    _emoteCooldownTimer?.cancel();
    _emoteCooldownTimer = Timer(emoteCooldown, () {
      if (state case final TableActive table when !isClosed) {
        emit(table.copyWith(emoteCoolingDown: false));
      }
    });
  }

  /// Shows [emote] of [seat] for a while, instead of their last one.
  void _showEmote(PlayerSeat seat, MatchEmote emote, {int? sentAtMs}) {
    final table = state;
    if (isClosed || table is! TableActive) return;
    _emoteTimers.remove(seat)?.cancel();
    emit(
      table.copyWith(
        emotes: {
          ...table.emotes,
          seat: (
            emote: emote,
            sentAtMs: sentAtMs ?? DateTime.now().millisecondsSinceEpoch,
          ),
        },
      ),
    );
    _emoteTimers[seat] = Timer(emoteDisplayDuration, () => _hideEmote(seat));
  }

  void _hideEmote(PlayerSeat seat) {
    _emoteTimers.remove(seat)?.cancel();
    if (state case final TableActive table when !isClosed) {
      emit(table.copyWith(emotes: {...table.emotes}..remove(seat)));
    }
  }

  /// Hides the reactions of others, or shows them again. The viewer goes on
  /// seeing their own, since the opponent sees them, too.
  void toggleMuteEmotes() {
    final current = state;
    if (current is! TableActive) return;
    _emotesMuted = !current.emotesMuted;
    emit(current.copyWith(emotesMuted: _emotesMuted));
    if (_emotesMuted) {
      PlayerSeat.values
          .where((seat) => seat != current.projectedState.viewer.seat)
          .forEach(_hideEmote);
    }
  }

  void _stopEmoteTimers() {
    _emoteCooldownTimer?.cancel();
    _botEmoteTimer?.cancel();
    for (final timer in _emoteTimers.values) {
      timer.cancel();
    }
    _emoteTimers.clear();
  }
}
