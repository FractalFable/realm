import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// A row that opens to show more below it.
class ExpandableTile extends StatelessWidget {
  /// Creates a row that is open or not.
  const ExpandableTile({
    required this.name,
    required this.id,
    required this.icon,
    required this.title,
    required this.isOpen,
    required this.onToggle,
    required this.builder,
    super.key,
    this.subtitle,
  });

  /// What tests call such a row. Its key also has the [id].
  final String name;

  /// Which row it is.
  final String id;

  /// In front of the [title].
  final IconData icon;

  /// The first line.
  final String title;

  /// The second line.
  final String? subtitle;

  /// Whether the rest is there.
  final bool isOpen;

  /// Opens or closes it.
  final VoidCallback onToggle;

  /// The rest.
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: .min,
    crossAxisAlignment: .stretch,
    children: [
      Semantics(
        identifier: '${name}_row',
        expanded: isOpen,
        child: RealmTile(
          key: ValueKey('${name}_$id'),
          leading: Icon(icon),
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle!),
          trailing: Icon(
            isOpen ? RealmIcons.chevronDown : RealmIcons.chevronRight,
          ),
          onPressed: onToggle,
        ),
      ),
      if (isOpen)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: builder(context),
        ),
    ],
  );
}
