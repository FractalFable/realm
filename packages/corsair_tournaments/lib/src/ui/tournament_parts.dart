import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// `4:07`.
String clockText(Duration left) {
  final seconds = (left.inMilliseconds / 1000).ceil();
  return '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
}

/// What the round with this [index] is called: `Round 2`, or in the bracket
/// `Final`.
String roundName(Tournament tournament, int index) {
  if (index < tournament.swissRounds) {
    return 'Round ${index + 1}';
  }
  var players = tournament.seeds.length;
  for (var i = tournament.swissRounds; i < index; i++) {
    players = (players / 2).ceil();
  }
  return switch (players) {
    <= 2 => 'Final',
    <= 4 => 'Semifinals',
    <= 8 => 'Quarterfinals',
    _ => 'Best of $players',
  };
}

/// How a tournament of so many [players] goes, in words.
String formatText(int players, int? bracketSize) {
  final rounds = counted(TournamentRules.swissRoundsFor(players), 'round');
  return switch (TournamentRules.fittingBracket(players, bracketSize)) {
    0 =>
      '$rounds of one game each. Players with the same record meet, and the '
          'best record wins.',
    2 =>
      '$rounds of one game each between players with the same record. Then the '
          'best two play the final, in which two of three games win.',
    final size =>
      '$rounds of one game each between players with the same record. Then the '
          'best $size play a bracket, in which two of three games win.',
  };
}

/// What to call [status].
String statusText(TournamentStatus status) => switch (status) {
  .signUp => 'Sign-up open',
  .running => 'Under way',
  .finished => 'Finished',
  .cancelled => 'Cancelled',
};

/// Shows [status].
class const StatusTag({required final TournamentStatus status, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmTag(
    tone: switch (status) {
      .signUp => .good,
      .running => .brand,
      .finished || .cancelled => .calm,
    },
    child: Text(statusText(status)),
  );
}

/// A part of the page with a [title] above its [children].
class const TournamentPanel({
  required final String title,
  required final List<Widget> children,

  /// Belongs to the title, such as how many there are.
  final Widget? trailing,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const .all(16),
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Wrap(
          alignment: .spaceBetween,
          crossAxisAlignment: .center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: context.texts.heading),
            ),
            ?trailing,
          ],
        ),
        ...children,
      ],
    ),
  );
}

/// One player or pairing in a [TournamentPanel].
class const TournamentRow({
  required final Widget child,

  /// Whether the player is in it.
  final bool isMarked = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: RealmStyle.of(context).plate(
        .control,
        color: isMarked
            ? colors.brandSoft
            : Color.lerp(colors.surface, colors.sunken, 0.5),
        line: isMarked ? colors.brand : null,
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 12, vertical: 10),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: isMarked ? colors.onBrandSoft : colors.ink),
          child: child,
        ),
      ),
    );
  }
}

/// Why the last thing did not work.
class const ProblemTag(final String problem, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: RealmTag(
      key: const ValueKey('corsair_tournament_problem'),
      tone: .bad,
      icon: const Icon(RealmIcons.warning),
      child: Text(problem),
    ),
  );
}

/// A page with only a [text], and mostly a [button] or two below it.
class const TournamentMessage({
  required final String name,
  required final String text,
  final Widget? button,
  final Widget? otherButton,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const .all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          key: ValueKey(name),
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Icon(RealmIcons.trophy, size: 40, color: context.colors.inkSoft),
            Text(text, textAlign: .center, style: context.texts.body),
            ?button,
            ?otherButton,
          ],
        ),
      ),
    ),
  );
}

/// Asks whether the player means it.
Future<bool> confirmInTournament(
  BuildContext context, {
  required String title,
  required String text,
  required String confirm,
}) async =>
    await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        key: const ValueKey('corsair_tournament_confirm_dialog'),
        title: Text(title),
        content: Text(text),
        actions: [
          NamedButton(
            name: 'corsair_tournament_confirm_no',
            label: 'Go Back',
            kind: RealmButton.quiet,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          NamedButton(
            name: 'corsair_tournament_confirm_yes',
            label: confirm,
            kind: RealmButton.new,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;

/// What to call the player with this [number] in a list.
String nameInList(TournamentDto dto, int number) {
  final name = dto.nameOf(number);
  return number != dto.me
      ? name
      : name == 'You'
      ? name
      : '$name (you)';
}

/// The name of a tournament, what there is to say about it, and the way back.
class const TournamentHeader({
  required final String title,
  required final String text,
  required final VoidCallback onBack,
  final TournamentStatus? status,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: .start,
    spacing: 4,
    children: [
      RealmIconButton(
        key: const ValueKey('corsair_tournament_back'),
        tooltip: 'All tournaments',
        onPressed: onBack,
        icon: const Icon(RealmIcons.arrowLeft),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: .start,
          spacing: 6,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: context.texts.title),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: .center,
              children: [
                Text(text, style: context.texts.body),
                if (status case final status?) StatusTag(status: status),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

/// The page of a tournament. [builder] also gets whether there is room for two
/// things beside each other.
class const TournamentPageLayout({
  required final List<Widget> Function({required bool isWide}) builder,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: const .all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: builder(
              isWide:
                  constraints.maxWidth >=
                  MediaQuery.textScalerOf(context).scale(900),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Two parts of a page, beside each other if it [isWide].
class const SideBySide(
  final Widget first,
  final Widget second, {
  required final bool isWide,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => isWide
      ? Row(
          crossAxisAlignment: .start,
          spacing: 16,
          children: [
            Expanded(child: first),
            Expanded(child: second),
          ],
        )
      : Column(
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [first, second],
        );
}

/// Whether the bracket of [tournament] takes the whole width of a page.
bool hasLargeBracket(Tournament tournament) =>
    tournament.seeds.length > 2 && tournament.rounds.last.isBracket;

/// Who won the tournament, and how far the player came.
class const WinnerCard({required final TournamentDto dto, super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ranking = TournamentRules.ranking(dto.tournament!);
    final place = switch (dto.me) {
      final me? => ranking.indexOf(me) + 1,
      null => 0,
    };
    return RealmCard(
      key: const ValueKey('corsair_tournament_winner'),
      padding: const .all(16),
      child: Row(
        spacing: 16,
        children: [
          Icon(RealmIcons.trophy, size: 40, color: context.colors.rare),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  place == 1
                      ? 'You won the tournament!'
                      : '${dto.nameOf(ranking.first)} won the tournament',
                  style: context.texts.title,
                ),
                if (place > 1)
                  Text(
                    'You are number $place of ${ranking.length}.',
                    style: context.texts.body,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
