import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import '../sound/table_sound.dart';
import 'checkpoint_dialog.dart';

/// Tells the player that the match of [active] has just ended, a moment after
/// the last blow was seen on the table.
///
/// A match that is already over when it opens has been told before, and the end
/// of a replay is none.
class const MatchEndNotice({
  required final TableActive active,

  /// What the button that leaves the table says.
  required final String exitLabel,

  /// Leaves the table, or `null` if there is nowhere to go.
  required final VoidCallback? onExit,

  /// How much of a page of some size is on the right of the table. The news is
  /// over the middle of the table, not of the page.
  required final double Function(Size page) besidesTable,

  /// Builds the table. While `isNews`, the player has yet to read about the end
  /// and close that, so the table does not tell it first.
  required final Widget Function({required bool isNews}) builder,
  super.key,
}) extends StatefulWidget {
  @override
  State<MatchEndNotice> createState() => _MatchEndNoticeState();
}

class _MatchEndNoticeState extends State<MatchEndNotice> {
  Timer? _soon;

  /// Whether the match has ended, and the player has not closed the news yet.
  bool _isNews = false;

  /// Whether the table is still there. The news fades out after it.
  bool _isHere = true;
  double _besides = 0;

  double _besidesTable(Size page) =>
      _isHere ? _besides = widget.besidesTable(page) : _besides;

  @override
  void activate() {
    super.activate();
    _isHere = true;
  }

  @override
  void deactivate() {
    _isHere = false;
    super.deactivate();
  }

  @override
  void didUpdateWidget(MatchEndNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.active;
    final after = widget.active;
    if (!_isEndOf(after, after.projectedState.matchId)) {
      _soon?.cancel();
      _isNews = false;
    } else if (before.mode == after.mode &&
        before.projectedState.matchId == after.projectedState.matchId &&
        !before.projectedState.isGameOver) {
      _soon?.cancel();
      _isNews = true;
      _soon = Timer(matchEndDelay, () => unawaited(_show()));
    }
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }

  Future<void> _show() async {
    final cubit = context.read<TableCubit>();
    await showRealmDialog<void>(
      context: context,
      builder: (_) => BlocProvider.value(
        value: cubit,
        child: _MatchEndDialog(
          end: widget.active,
          table: context,
          exitLabel: widget.exitLabel,
          onExit: widget.onExit,
          besidesTable: _besidesTable,
        ),
      ),
    );
    if (mounted) setState(() => _isNews = false);
  }

  @override
  Widget build(BuildContext context) => widget.builder(isNews: _isNews);
}

/// Whether [state] still shows the end of the match [matchId].
bool _isEndOf(TableState state, String matchId) =>
    state is TableActive &&
    state.mode != .replay &&
    state.projectedState.isGameOver &&
    state.projectedState.matchId == matchId;

/// Who has won, in a few words to the player.
String matchEndTitle(TableActive end) {
  final winner = end.projectedState.winner;
  return switch (winner) {
    null => "It's a draw",
    _ when end.ownSeat == null => '${end.handleOf(winner)} won',
    _ when end.ownSeat == winner => 'You won!',
    _ => 'You lost',
  };
}

/// Why the match is over, as a sentence to the player, or `null` if nobody said.
String? matchEndReason(TableActive end, GameWords words) {
  final ProjectedGameState(:winner, :endReason) = end.projectedState;
  if (winner == null) return null;
  final loser = winner.opponent;
  final isYou = end.ownSeat == loser;
  final who = isYou ? 'You' : end.handleOf(loser);
  return switch (endReason) {
    .zeroLifeDamage => '$who took damage with no ${words.life} left.',
    .deckOut =>
      isYou
          ? 'Your deck ran out of cards.'
          : 'The deck of $who ran out of cards.',
    .concede => '$who conceded.',
    .disconnectForfeit => '$who lost the connection for too long.',
    .effect => 'The effect of a card decided the match.',
    .timeLimit => '$who ran out of time.',
    .roundTime =>
      'The time for this game was over, and '
          '${end.ownSeat == winner ? 'you were' : '${end.handleOf(winner)} was'} '
          'ahead.',
    null => null,
  };
}

/// What there is to know about another match with the same opponent.
String? rematchNote(TableActive active) {
  final opponent = active.topHandle;
  return switch (active.rematch) {
    MatchRematchMessage(nextMatchId: _?) => 'The rematch begins.',
    MatchRematchMessage(opponentHere: false) => '$opponent has left.',
    MatchRematchMessage(:final problem?) => problem,
    MatchRematchMessage(asked: true) => 'Waiting for $opponent to accept.',
    MatchRematchMessage(opponentAsked: true, wasRated: true) =>
      '$opponent wants a rematch, without ratings.',
    MatchRematchMessage(opponentAsked: true) => '$opponent wants a rematch.',
    MatchRematchMessage(wasRated: true) => 'A rematch does not change ratings.',
    _ => null,
  };
}

/// The rematch that the viewer of [active] can ask for or accept, if any.
MatchRematchMessage? openRematch(TableActive active) =>
    switch (active.rematch) {
      final rematch?
          when !rematch.asked &&
              rematch.opponentHere &&
              rematch.nextMatchId == null =>
        rematch,
      _ => null,
    };

/// What the button for [rematch] says.
String rematchLabel(MatchRematchMessage rematch) =>
    rematch.opponentAsked ? 'Accept Rematch' : 'Rematch';

class const _MatchEndDialog({
  required final TableActive end,

  /// The table behind this, which is still there when this has closed.
  required final BuildContext table,
  required final String exitLabel,
  required final VoidCallback? onExit,
  required final double Function(Size page) besidesTable,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocConsumer<TableCubit, TableState>(
    // Such as when the rematch begins, which nobody has to wait for.
    listenWhen: (_, state) => !_isEndOf(state, end.projectedState.matchId),
    listener: (context, _) {
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    },
    buildWhen: (_, state) => _isEndOf(state, end.projectedState.matchId),
    builder: (context, state) {
      final active = _isEndOf(state, end.projectedState.matchId)
          ? state as TableActive
          : end;
      // Dark in every theme, like the band of a new turn.
      return RealmTheme(
        style: RealmStyle(
          AppBranding(
            name: 'Table', // Shown nowhere.
            primaryColorArgb: RealmStyle.of(context).brand.toARGB32(),
          ),
          brightness: .dark,
          finish: RealmStyle.of(context).finish,
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, page) {
              final besides = besidesTable(page.biggest);
              return Padding(
                padding: EdgeInsets.only(right: besides),
                child: Center(
                  child: _build(
                    context,
                    active,
                    Size(page.maxWidth - besides, page.maxHeight),
                  ),
                ),
              );
            },
          ),
        ),
      );
    },
  );

  /// The news, on a table as large as [room].
  Widget _build(BuildContext context, TableActive active, Size room) {
    final cubit = context.read<TableCubit>();
    final texts = context.texts;
    final winner = active.projectedState.winner;
    final hasWon = winner != null && (active.ownSeat ?? winner) == winner;
    final note = active.isTry
        ? 'This was a try, so it does not count.'
        : rematchNote(active);
    // A phone on its side has no room for more than words and buttons.
    final hasIcon = room.height >= 480;
    final panelWidth = math.min(
      room.width - 24,
      (room.width * 0.6).clamp(400, 860).toDouble(),
    );
    final isWide = panelWidth >= 560;
    final letters = math
        .min(panelWidth * 0.17, room.height * 0.15)
        .clamp(44, 140)
        .toDouble();
    final color = hasWon ? BannerColors.own : BannerColors.other;

    /// Closes this first, because [then] can lead away from the table.
    VoidCallback closing([VoidCallback? then]) => () {
      Navigator.of(context).pop();
      then?.call();
    };
    Widget button(
      String name,
      Widget Function(Key key, Widget child) build,
      String label,
    ) {
      final id = 'corsair_match_end_$name';
      return Semantics(
        identifier: id,
        child: SizedBox(
          width: isWide ? 230 : double.infinity,
          child: build(ValueKey(id), Text(label, textAlign: .center)),
        ),
      );
    }

    final buttons = [
      if (active.isTry)
        button(
          'review',
          (key, child) => RealmButton(
            key: key,
            onPressed: closing(() => unawaited(cubit.backToReplay())),
            child: child,
          ),
          'Back to Review',
        )
      else if (onExit case final onExit?)
        button(
          'exit',
          (key, child) =>
              RealmButton(key: key, onPressed: closing(onExit), child: child),
          exitLabel,
        ),
      if (active.isTry)
        button(
          'try_again',
          (key, child) => RealmButton.outline(
            key: key,
            onPressed: closing(
              cubit.canGoBackToCheckpoint
                  ? () => unawaited(goBackToCheckpoint(table, cubit))
                  : cubit.tryAgain,
            ),
            child: child,
          ),
          cubit.canGoBackToCheckpoint ? 'Back to Checkpoint' : 'Try Again',
        )
      else if (cubit.canPlayAgain)
        button(
          'play_again',
          (key, child) => RealmButton.outline(
            key: key,
            onPressed: closing(() => unawaited(cubit.playAgain())),
            child: child,
          ),
          'Play Again',
        )
      else if (openRematch(active) case final rematch?)
        button(
          'rematch',
          (key, child) => RealmButton.outline(
            key: key,
            // This stays open and says what the opponent answers.
            onPressed: active.reconnecting
                ? null
                : () => unawaited(cubit.askForRematch()),
            child: child,
          ),
          rematchLabel(rematch),
        ),
      button(
        'close',
        (key, child) =>
            RealmButton.outline(key: key, onPressed: closing(), child: child),
        'Look at the Board',
      ),
    ];

    return _Panel(
      key: const ValueKey('corsair_match_end'),
      width: panelWidth,
      color: color,
      hasRays: hasWon,
      child: SingleChildScrollView(
        padding: isWide
            ? const .symmetric(horizontal: 40, vertical: 32)
            : const .fromLTRB(20, 24, 20, 20),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: isWide ? 12 : 8,
          children: [
            if (hasIcon)
              Icon(
                hasWon ? RealmIcons.trophy : RealmIcons.flagPennant,
                size: letters * 0.85,
                color: color,
              ),
            Semantics(
              header: true,
              namesRoute: true,
              container: true,
              child: _Landing(
                child: FittedBox(
                  fit: .scaleDown,
                  child: Padding(
                    // Room for the outline.
                    padding: EdgeInsets.symmetric(horizontal: letters * 0.1),
                    child: BannerLetters(
                      key: const ValueKey('corsair_match_end_title'),
                      text: matchEndTitle(active),
                      color: color,
                      size: letters,
                    ),
                  ),
                ),
              ),
            ),
            if (matchEndReason(active, cubit.catalog.words) case final reason?)
              Text(
                reason,
                style: isWide ? texts.body.copyWith(fontSize: 21) : texts.body,
                textAlign: .center,
              ),
            if (note != null)
              Text(
                note,
                style: texts.small.copyWith(color: texts.color),
                textAlign: .center,
              ),
            SizedBox(height: isWide ? 12 : 4),
            if (isWide)
              Wrap(
                alignment: .center,
                spacing: 16,
                runSpacing: 12,
                children: buttons,
              )
            else
              ...buttons,
          ],
        ),
      ),
    );
  }
}

/// Lets [child] land from close up, like the words of a new turn.
class const _Landing({required final Widget child}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(
      begin: MediaQuery.disableAnimationsOf(context) ? 1 : 1.7,
      end: 1,
    ),
    duration: const Duration(milliseconds: 350),
    curve: Curves.easeOutCubic,
    builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
    child: child,
  );
}

/// The dark sheet behind the news, through which the table can only just be
/// seen.
class const _Panel({
  required final double width,

  /// The color of the news.
  required final Color color,

  /// Whether light shines from behind the picture.
  required final bool hasRays,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final edge = BannerEdge(color: color, height: 4);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: SizedBox(
        width: width,
        child: Semantics(
          role: .alertDialog,
          scopesRoute: true,
          explicitChildNodes: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: Leaf.sheet,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: hasRays ? 0.35 : 0.12),
                  blurRadius: 48,
                  // Not below the sheet, which would make it less dark.
                  blurStyle: .outer,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: Leaf.sheet,
              child: CustomPaint(
                painter: _PanelPainter(color: color, hasRays: hasRays),
                child: Stack(
                  children: [
                    child,
                    Positioned(top: 0, left: 0, right: 0, child: edge),
                    Positioned(bottom: 0, left: 0, right: 0, child: edge),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class const _PanelPainter({
  required final Color color,
  required final bool hasRays,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = BannerColors.sheet);
    final center = Offset(size.width / 2, math.min(size.height * 0.25, 90));
    final reach = size.longestSide * 0.62;
    final light = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: hasRays ? 0.3 : 0.12),
          color.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: reach));
    if (!hasRays) {
      canvas.drawCircle(center, reach, light);
      return;
    }
    const rays = 14;
    const step = 2 * math.pi / rays;
    final path = Path();
    for (var i = 0; i < rays; i++) {
      final start = i * step;
      path
        ..moveTo(center.dx, center.dy)
        ..lineTo(
          center.dx + reach * math.cos(start),
          center.dy + reach * math.sin(start),
        )
        ..lineTo(
          center.dx + reach * math.cos(start + step / 2),
          center.dy + reach * math.sin(start + step / 2),
        )
        ..close();
    }
    canvas.drawPath(path, light);
  }

  @override
  bool shouldRepaint(_PanelPainter old) =>
      old.color != color || old.hasRays != hasRays;
}
