import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/coach_cubit.dart';
import '../cubit/table_state.dart';
import '../cubit/teacher_cubit.dart';
import 'coach.dart';

/// What a teacher explains about one situation.
typedef TeacherNote = ({String title, String text});

/// Explains [moment] at [table] to somebody who has never played, with the
/// numbers that are there now.
TeacherNote noteOn(
  TeacherMoment moment,
  TableActive table,
  CardCatalog catalog,
) {
  final words = catalog.words;
  final GameWords(:energy, :life, :leader, :character) = words;
  final own = table.bottomBoard;
  final state = table.projectedState;
  int power(PlayerSeat seat, CardInstance card) =>
      state.effectivePower(seat, card, catalog);
  final step = catalog.rules.attachedPower;
  final (title, text) = switch (moment) {
    .turnOrder => (
      'Who begins?',
      'Whoever goes first is a turn ahead, but their very first turn is a '
          'smaller one. Both are fine, so just pick one.',
    ),
    .firstHand => (
      'Your first cards',
      'The number at the top left of a card is what it costs, and the one at '
          'the top right is its power. Keep these cards if some of them are '
          'cheap. If not, take new ones, but only once.',
    ),
    .ownTurn => (
      'How a turn works',
      'You have ${own.activeEnergy} $energy now, and more in each turn. Cards '
          'that you can pay for stand out in your hand: play one, and it goes '
          'to your side of the table. You can also save your $energy for '
          'something else.',
    ),
    .lastHit => (
      'One hit to win',
      'They have no $life left. If one more attack hits their $leader, you win '
          'the match. Use all that you have for it.',
    ),
    .attack => (
      'You can attack',
      'Pick your $leader or a $character that is ready, then their $leader. It '
          'hits if your power is at least as high as the '
          '${power(table.topSeat, table.topBoard.leader)} there, and takes one '
          'of their ${table.topBoard.life.length} $life. Whoever attacks turns '
          'sideways until your next turn.',
    ),
    .giveEnergy => (
      '$energy makes stronger',
      'Give $energy to your $leader or a $character before it attacks. Each '
          'one adds $step power for this turn, and you get it back in your '
          'next one.',
    ),
    .attackCharacter => (
      'You can attack a $character, too',
      'One that is turned sideways can be attacked. If your power is at least '
          'as high, it goes to the ${words.trash}. Do that to one that would '
          'hurt you, and attack the $leader otherwise.',
    ),
    .lastLife => (
      'Careful now',
      'You have no $life left, so the next hit on your $leader loses the '
          'match. Keep cards with a ${words.counter} number, and a '
          '${words.keyword(.blocker)} if you have one.',
    ),
    .endTurn => (
      'Nothing left to do',
      'You have used all that you can in this turn. End it with the button on '
          'the right. Then your opponent plays, and you defend.',
    ),
    .block => (
      'Do you want to block?',
      'They attack with ${_attack(table, power)}. Your '
          '${words.keyword(.blocker)} can take this hit instead. It turns '
          'sideways for that, and it is lost if it has no more power than the '
          'attack.',
    ),
    .counter => (
      'You are attacked',
      'It is ${_attack(table, power)} power against your '
          '${_defense(table, power)}. To stop it, you need more than they '
          'have. Cards with a number such as +1000 in your hand add that much, '
          'and are used up. To let an attack hit you early in the match is '
          'fine: you get the $life card into your hand.',
    ),
    .lifeTrigger => (
      'Your $life helps you',
      'The $life card that you just lost has a ${words.trigger}. You can use '
          'it now for free, or take the card into your hand instead.',
    ),
    .cardAsks => (
      'A card asks you something',
      'What you just did has an effect, and you decide how it goes on. Read '
          'the question, then pick a card or an answer that stands out.',
    ),
  };
  return (title: title, text: text);
}

int _attack(TableActive table, int Function(PlayerSeat, CardInstance) power) =>
    _powerOf(table, table.projectedState.battle?.attackerInstanceId, power);

int _defense(TableActive table, int Function(PlayerSeat, CardInstance) power) =>
    _powerOf(table, table.projectedState.battle?.targetInstanceId, power);

int _powerOf(
  TableActive table,
  String? id,
  int Function(PlayerSeat, CardInstance) power,
) {
  final found = id == null ? null : table.projectedState.findInPlay(id);
  return found == null ? 0 : power(found.$1, found.$2);
}

/// What the teacher of a lesson says now: the move that it would make and why,
/// or what it thinks of the last one while the player thinks about the next.
class TeacherLine extends StatelessWidget {
  /// Creates a [TeacherLine] for [table].
  const TeacherLine({required this.table, required this.catalog, super.key});

  final TableActive table;
  final CardCatalog catalog;

  /// As high as the line between the boards and the free room around it.
  static const double heightBetweenBoards = 72;

  /// It is always as high, so that no card moves. A page that [isLow] has less
  /// room for it.
  static double heightFor(double textScale, {required bool isLow}) =>
      (isLow ? 48 : 72) * textScale.clamp(1, 1.6);

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<CoachCubit>();
    final coach = cubit.state;
    final colors = context.colors;
    final advice = coach.adviceFor(table);
    final remark = cubit.remark;
    final asks =
        advice == null &&
        cubit.lesson == .letsThink &&
        table.isInteractive &&
        (coach is CoachThinks || coach is CoachSays);
    final (first, second) = switch (coach) {
      _ when table.projectedState.isGameOver => ('The match is over.', null),
      _ when advice != null => (
        '${advice.isClear || advice.winNow != null ? 'I would' : 'Maybe'} '
            '${_moveOf(advice.best)}.',
        advice.best.why,
      ),
      _ when asks => (
        cubit.wantsIdea
            ? 'Let me think.'
            : 'What would you do? Tap here for my idea.',
        _said(remark),
      ),
      CoachFailed() => ('I have no idea for this one.', _said(remark)),
      CoachThinks() => ('Let me think.', null),
      _
          when table.isTurnStarting &&
              table.projectedState.activePlayer == table.ownSeat =>
        ('Your turn starts.', _said(remark)),
      _ when !table.isInteractive => (
        'Watch what your opponent does.',
        _said(remark),
      ),
      _ => ('Go on, there is only one thing to do.', _said(remark)),
    };
    // It gets smaller where that is too much.
    final style = context.texts.body.copyWith(color: colors.ink, height: 1.2);
    return Semantics(
      identifier: 'corsair_coach_line',
      liveRegion: true,
      child: RealmPressable(
        key: const ValueKey('corsair_coach_line'),
        corners: BorderRadius.circular(12),
        onPressed: asks && !cubit.wantsIdea
            ? cubit.showIdea
            : () => unawaited(
                showCoachDialog(
                  context,
                  cubit,
                  advice,
                  note: switch (teacherMomentsOf(table, catalog)) {
                    [final moment, ...] => noteOn(moment, table, catalog),
                    [] => null,
                  },
                ),
              ),
        child: Container(
          height: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.rare, width: 2),
          ),
          child: Row(
            spacing: 8,
            children: [
              Icon(RealmIcons.robot, size: 26, color: colors.rare),
              Expanded(
                child: FittedText(
                  TextSpan(
                    style: style,
                    children: [
                      TextSpan(
                        text: first,
                        style: style.copyWith(fontWeight: .w700),
                      ),
                      if (second != null) TextSpan(text: '\n$second'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// To pass can also mean that there was no Counter before.
  String _moveOf(CoachIdea idea) => idea.action is PassCounterStepAction
      ? 'add no ${catalog.words.counter}'
      : idea.move;

  String? _said(({TeacherVerdict verdict, CoachIdea idea})? remark) =>
      switch (remark) {
        null => null,
        (verdict: .same, idea: _) => 'Good move! I would have done the same.',
        (verdict: .fine, idea: _) => 'That was about as good as my own idea.',
        (verdict: .other, :final idea) => [
          'Last time, I would have chosen this: ${_moveOf(idea)}.',
          ?idea.why,
        ].join(' '),
      };
}

/// A [note] of the teacher on top of the table, until the player closes it or
/// goes on.
class const TeacherNoteCard({
  required final TeacherNote note,
  required final VoidCallback onClose,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    return Semantics(
      identifier: 'corsair_teacher_note',
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('corsair_teacher_note'),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.rare, width: 2),
        ),
        child: Column(
          crossAxisAlignment: .stretch,
          mainAxisSize: .min,
          spacing: 6,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(RealmIcons.robot, size: 24, color: colors.rare),
                Expanded(child: Text(note.title, style: texts.name)),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Text(note.text, style: texts.body),
              ),
            ),
            Align(
              alignment: .centerRight,
              child: NamedButton(
                name: 'corsair_teacher_note_close',
                kind: RealmButton.new,
                onPressed: onClose,
                label: 'Got It',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
