import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// How wide pages with cards are, so that the cards can be read.
const double cardPageWidth = 1240;

/// How a run goes, such as one in the arena or a voyage, and what to do with
/// it: a line above every page of it.
class const RunStatusBar({
  /// How it goes, from the left.
  required final List<Widget> status,

  /// On the right.
  required final List<Widget> actions,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.colors.line)),
    ),
    child: Padding(
      padding: const .fromLTRB(16, 4, 8, 4),
      child: Wrap(
        alignment: .spaceBetween,
        crossAxisAlignment: .center,
        spacing: 12,
        children: [
          // In two lines where large text leaves no room for one.
          Wrap(crossAxisAlignment: .center, spacing: 16, children: status),
          Row(mainAxisSize: .min, children: actions),
        ],
      ),
    ),
  );
}

/// What can still go wrong, as hearts: [left] of [all]. The others are broken.
class const Hearts({
  required final int left,
  required final int all,

  /// What a screen reader says.
  required final String label,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    child: Row(
      mainAxisSize: .min,
      children: [
        for (var heart = 1; heart <= all; heart++)
          Icon(
            heart <= left ? RealmIcons.heart : RealmIcons.heartBreak,
            size: 22,
            color: heart <= left
                ? context.colors.danger
                : context.colors.lineStrong,
          ),
      ],
    ),
  );
}

/// An amount with an icon, such as gold.
class const IconCount({
  required final IconData icon,
  required final String text,

  /// What a screen reader says.
  required final String label,

  /// The key of [text].
  required final String name,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    excludeSemantics: true,
    child: Row(
      mainAxisSize: .min,
      spacing: 4,
      children: [
        Icon(icon, size: 22, color: context.colors.ember),
        Text(text, key: ValueKey(name), style: context.texts.label),
      ],
    ),
  );
}

/// The next opponent of a run: a large [card] with [words] and buttons beside
/// it, or below each other where it is narrow.
class const OpponentCard({
  required final Widget card,
  required final Widget words,

  /// How wide the [card] is where it lies below the [words].
  final double narrowWidth = 240,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const .all(16),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 560;
        final picture = SizedBox(
          width: isNarrow ? narrowWidth : 300,
          child: SelectionContainer.disabled(child: card),
        );
        return isNarrow
            ? Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                // The button first: a card with much text is tall.
                children: [
                  words,
                  Center(child: picture),
                ],
              )
            : Row(
                crossAxisAlignment: .start,
                spacing: 20,
                children: [
                  picture,
                  Expanded(child: words),
                ],
              );
      },
    ),
  );
}
