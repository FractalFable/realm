import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/coach_cubit.dart';
import '../cubit/table_cubit.dart';
import '../cubit/table_state.dart';
import '../cubit/teacher_cubit.dart';
import 'teacher.dart';

/// Gives the table below it a [CoachCubit].
class CoachScope extends StatelessWidget {
  /// Creates a [CoachScope].
  const CoachScope({
    required this.openCoach,
    required this.storage,
    required this.child,
    this.lesson,
    super.key,
  });

  /// How the coach teaches, or `null` for a match that is no lesson.
  final LessonHelp? lesson;

  /// `null` for an app without a coach.
  final OpenCoach? openCoach;
  final AppStorage? storage;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final table = context.select<TableCubit, TableCubit>((table) => table);
    return MultiBlocProvider(
      // Other cards come with another table.
      key: ObjectKey(table),
      providers: [
        BlocProvider(
          create: (_) => CoachCubit(
            table: table,
            open: openCoach,
            storage: storage,
            lesson: lesson,
          ),
        ),
        BlocProvider(
          create: (context) => TeacherCubit(
            table: table,
            coach: context.read(),
            storage: storage,
            lesson: lesson,
          ),
        ),
      ],
      child: child,
    );
  }
}

/// Below this, the attacks of the turn can well fail, and the coach says so.
const _surelyWins = 0.8;

/// The [name] of the player at [seat], with a mark if they have asked the coach
/// in this online match. Everybody at the table sees it.
class NameWithCoach extends StatelessWidget {
  /// Creates a [NameWithCoach].
  const NameWithCoach({
    required this.active,
    required this.seat,
    required this.name,
    super.key,
  });

  final TableActive active;
  final PlayerSeat seat;
  final Widget name;

  @override
  Widget build(BuildContext context) {
    if (!active.coachedSeats.contains(seat)) return name;
    final says = active.ownSeat == seat
        ? 'You play with the coach'
        : '${active.handleOf(seat)} plays with the coach';
    return Row(
      mainAxisSize: .min,
      spacing: 4,
      children: [
        Flexible(child: name),
        RealmTooltip(
          message: says,
          child: Icon(
            RealmIcons.robot,
            key: ValueKey('corsair_coached_${seat.name}'),
            size: 16,
            color: context.colors.rare,
            semanticLabel: says,
          ),
        ),
      ],
    );
  }
}

/// How likely something is, without more digits than the bot can know.
String _percent(double chance) => '${(chance * 100).round()}%';

/// What the coach says now, in one or two lines. A tap shows the rest.
class CoachLine extends StatelessWidget {
  /// Creates a [CoachLine] for [table].
  const CoachLine({required this.table, super.key});

  final TableActive table;

  /// It is always as high, so that no card moves.
  static double heightFor(double textScale) => 44 * textScale.clamp(1, 1.6);

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CoachCubit>();
    final coach = cubit.state;
    final colors = context.colors;
    final texts = context.texts;
    final advice = coach.adviceFor(table);
    final soft = texts.small.copyWith(color: colors.inkSoft, height: 1.15);
    final (start, text) = switch (coach) {
      _ when table.projectedState.isGameOver => (null, 'The match is over.'),
      CoachSays() when advice != null => (
        advice.winNow != null && advice.winNow! >= _surelyWins
            ? 'Win now: '
            : advice.isClear
            ? 'Best: '
            : 'Maybe: ',
        advice.best.move,
      ),
      CoachFailed() => (null, 'The coach has no advice for this one.'),
      CoachThinks() => (null, 'The coach is thinking.'),
      _ => (null, 'The coach waits for your next choice.'),
    };
    final chance = advice?.best.chance;
    return Semantics(
      identifier: 'corsair_coach_line',
      liveRegion: true,
      child: RealmPressable(
        key: const ValueKey('corsair_coach_line'),
        corners: BorderRadius.circular(12),
        onPressed: () => unawaited(showCoachDialog(context, cubit, advice)),
        child: Container(
          height: heightFor(MediaQuery.textScalerOf(context).scale(10) / 10),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.rare, width: 2),
          ),
          child: Row(
            spacing: 8,
            children: [
              Icon(RealmIcons.robot, size: 22, color: colors.rare),
              Expanded(
                child: FittedText(
                  TextSpan(
                    style: start == null
                        ? soft
                        : soft.copyWith(color: colors.ink, fontWeight: .w600),
                    children: [
                      if (start != null) TextSpan(text: start, style: soft),
                      TextSpan(text: text),
                    ],
                  ),
                ),
              ),
              if (chance != null)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: _percent(chance),
                        style: texts.name.copyWith(color: colors.ink),
                      ),
                      TextSpan(text: ' to win', style: soft),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [text] in two lines, smaller if it needs more: the number at the end of a
/// card's name tells it from its namesakes, so nothing is cut off.
class const FittedText(final TextSpan text, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // No width is ever enough for what starts without any.
      if (box.maxWidth <= 0) return const SizedBox.shrink();
      final painter = TextPainter(
        text: text,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );
      var width = box.maxWidth;
      while (width < 4000) {
        painter.layout(maxWidth: width);
        final scale = box.maxWidth / width;
        if (painter.height * scale <= box.maxHeight) break;
        width *= 1.1;
      }
      painter.dispose();
      return FittedBox(
        fit: .scaleDown,
        alignment: .centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Text.rich(text),
        ),
      );
    },
  );
}

/// Shows all of [advice], what a player should know about it, and how to do
/// without it.
///
/// A teacher begins with the [note] on what the player has to decide.
Future<void> showCoachDialog(
  BuildContext context,
  CoachCubit coach,
  CoachAdvice? advice, {
  TeacherNote? note,
}) => showRealmDialog<void>(
  context: context,
  builder: (dialogContext) {
    final texts = dialogContext.texts;
    final small = texts.small.copyWith(color: dialogContext.colors.inkSoft);
    return RealmDialog(
      key: const ValueKey('corsair_coach_dialog'),
      title: Text(coach.lesson == null ? 'Coach' : 'Your Teacher'),
      content: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        spacing: 12,
        children: [
          if (note != null) ...[
            Text(note.title, style: texts.name),
            Text(note.text, style: texts.body),
          ],
          if (advice != null) ...[
            Text(switch (advice) {
              CoachAdvice(:final winNow?) =>
                'The attacks of this turn win in about '
                    '${_percent(winNow)} of the cases:',
              CoachAdvice(isClear: true) =>
                'The first idea looks better than the others:',
              CoachAdvice(ideas: [_]) => 'The bot has one idea:',
              _ => 'No move is clearly the best here:',
            }, style: texts.body),
            for (final (index, idea) in advice.ideas.indexed)
              Column(
                key: ValueKey('corsair_coach_idea_$index'),
                crossAxisAlignment: .start,
                children: [
                  Text(idea.move, style: texts.name),
                  if (idea.why case final why?) Text(why, style: texts.body),
                  if (idea.chance case final chance?)
                    Text('${_percent(chance)} to win', style: small),
                ],
              ),
          ],
          Text(
            '${coach.lesson == null ? 'The coach' : 'Your teacher'} is the bot that you can also play against. It sees only '
            'what you see and guesses the rest, so its numbers are rough and it '
            'can be wrong. You decide.',
            style: small,
          ),
        ],
      ),
      actions: [
        Semantics(
          identifier: 'corsair_coach_off',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_coach_off'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              if (coach.isOn && !coach.isClosed) coach.toggle();
            },
            child: const Text('Turn Off'),
          ),
        ),
        Semantics(
          identifier: 'corsair_coach_close',
          child: RealmButton(
            key: const ValueKey('corsair_coach_close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    );
  },
);

/// Gives the panel below it the [line] of the coach, where the panel can cover
/// the usual place of that.
class CoachOnPanel extends InheritedWidget {
  /// Creates a [CoachOnPanel].
  const CoachOnPanel({required this.line, required super.child, super.key});

  final Widget? line;

  /// The line for the panel at [context], or `null` if it is elsewhere.
  static Widget? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoachOnPanel>()?.line;

  @override
  bool updateShouldNotify(CoachOnPanel old) => old.line != line;
}

/// Marks the corners of a card that the coach has an idea about. Its border
/// already says what the player can do with it.
class const CoachMark({
  required final bool isOn,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: isOn
        ? _CornerPainter(
            color: context.colors.rare,
            around: context.colors.ground,
          )
        : null,
    child: child,
  );
}

class const _CornerPainter({
  required final Color color,

  /// Below it, so that it is seen on any picture.
  required final Color around,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final length = size.width * 0.24;
    final card = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.save();
    // Only the corners are left of the border.
    final corners = Path();
    for (final x in [0.0, size.width - length]) {
      for (final y in [0.0, size.height - length]) {
        corners.addRect(Rect.fromLTWH(x, y, length, length).inflate(3));
      }
    }
    canvas.clipPath(corners);
    final width = math.max(3, size.width * 0.045).toDouble();
    Paint line(Color color, double width) => Paint()
      ..style = .stroke
      ..strokeWidth = width
      ..color = color;
    canvas
      ..drawRRect(card.deflate(width / 2), line(around, width + 3))
      ..drawRRect(card.deflate(width / 2), line(color, width))
      ..restore();
  }

  @override
  bool shouldRepaint(_CornerPainter old) =>
      old.color != color || old.around != around;
}
