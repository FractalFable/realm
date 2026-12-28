import 'package:flutter/widgets.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

/// Moves a part of a note one place, or `null` for a way that it cannot go.
typedef BlockMoves = ({VoidCallback? up, VoidCallback? down});

enum _Action { up, down, delete }

/// What people can do with a part of a note: move it, delete it, and for a text
/// also change its style.
class BlockMenu extends StatelessWidget {
  /// Creates the button that opens the menu.
  const BlockMenu({
    required this.name,
    required this.moves,
    required this.onDelete,
    super.key,
    this.style,
    this.styles = const {},
    this.onStyle,
  });

  /// The key and the identifier of the button.
  final String name;

  /// Where the part can go.
  final BlockMoves moves;

  /// Takes the part away.
  final VoidCallback onDelete;

  /// The style that a text has now.
  final RichTextStyle? style;

  /// The names of the styles that it can have.
  final Map<RichTextStyle, String> styles;

  /// Gets a new style.
  final ValueChanged<RichTextStyle>? onStyle;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: RealmMenuButton<Enum>(
      key: ValueKey(name),
      tooltip: 'Change this part',
      selected: style,
      options: [
        if (moves.up != null)
          const RealmOption(
            value: _Action.up,
            identifier: 'grimoire_block_up',
            key: ValueKey('grimoire_block_up'),
            icon: Icon(RealmIcons.arrowUp),
            child: Text('Move up'),
          ),
        if (moves.down != null)
          const RealmOption(
            value: _Action.down,
            identifier: 'grimoire_block_down',
            key: ValueKey('grimoire_block_down'),
            icon: Icon(RealmIcons.arrowDown),
            child: Text('Move down'),
          ),
        for (final MapEntry(key: style, value: name) in styles.entries)
          RealmOption(
            value: style,
            identifier: 'grimoire_text_style_${style.name}',
            key: ValueKey('grimoire_text_style_${style.name}'),
            child: Text(name),
          ),
        const RealmOption(
          value: _Action.delete,
          identifier: 'grimoire_text_delete',
          key: ValueKey('grimoire_text_delete'),
          icon: Icon(RealmIcons.delete),
          child: Text('Delete this part'),
        ),
      ],
      onSelected: (choice) => switch (choice) {
        _Action.up => moves.up?.call(),
        _Action.down => moves.down?.call(),
        _Action.delete => onDelete(),
        final RichTextStyle style => onStyle?.call(style),
        _ => null,
      },
    ),
  );
}
