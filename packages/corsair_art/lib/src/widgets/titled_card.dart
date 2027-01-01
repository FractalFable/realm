import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'named.dart';

/// A heading with an [icon] in front.
class const IconHeading({
  required final IconData icon,
  required final String title,

  /// If it is not that of the brand.
  final Color? iconColor,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Icon(icon, size: 20, color: iconColor ?? context.colors.brand),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(title, style: context.texts.name),
        ),
      ),
    ],
  );
}

/// A card with an [IconHeading] and [children] from the top to the bottom.
class const TitledCard({
  required final IconData icon,
  required final String title,
  required final List<Widget> children,
  final Color? iconColor,

  /// How to read what is in it.
  final String? hint,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const .all(16),
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        IconHeading(icon: icon, title: title, iconColor: iconColor),
        if (hint case final hint?) Text(hint, style: context.texts.small),
        ...children,
      ],
    ),
  );
}

/// A card with a long list of [rows]. It shows the first [limit] of them until
/// the player asks for the rest.
class const LongListCard({
  /// The start of all keys and identifiers in it.
  required final String name,
  required final IconData icon,
  required final String title,

  required final List<Widget> rows,

  /// How to read them.
  final String? hint,
  final int limit = 12,

  /// A control above the rows.
  final Widget? action,

  /// A control below the rows.
  final Widget? footer,
  super.key,
}) extends StatefulWidget {
  @override
  State<LongListCard> createState() => _LongListCardState();
}

class _LongListCardState extends State<LongListCard> {
  bool _showsAll = false;

  static Widget _below(Widget control) => Padding(
    padding: const .fromLTRB(8, 4, 8, 0),
    child: Align(alignment: .centerLeft, child: control),
  );

  @override
  Widget build(BuildContext context) {
    final LongListCard(:rows, :limit, :title) = widget;
    // One more line takes no more room than the button would.
    final isLong = rows.length > limit + 1;
    final all = 'Show all ${rows.length}';
    return RealmCard(
      padding: const .symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Padding(
            padding: const .fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 4,
              children: [
                IconHeading(icon: widget.icon, title: title),
                if (widget.hint case final hint?)
                  Text(hint, style: context.texts.small),
                if (widget.action case final action?)
                  Padding(
                    padding: const .only(top: 8),
                    child: Align(alignment: .centerLeft, child: action),
                  ),
              ],
            ),
          ),
          ...isLong && !_showsAll ? rows.take(limit) : rows,
          if (isLong)
            _below(
              NamedButton(
                name: '${widget.name}_all',
                kind: RealmButton.quiet,
                onPressed: () => setState(() => _showsAll = !_showsAll),
                icon: _showsAll ? RealmIcons.chevronUp : RealmIcons.chevronDown,
                label: _showsAll ? 'Show fewer' : all,
                semanticsLabel: '${_showsAll ? 'Show fewer' : all}, $title',
              ),
            ),
          if (widget.footer case final footer?) _below(footer),
        ],
      ),
    );
  }
}
