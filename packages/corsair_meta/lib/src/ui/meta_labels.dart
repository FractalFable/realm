import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// `0.703` as `70%`.
String percent(double share) => '${(share * 100).round()}%';

/// Like [percent], or a dash if there is nothing to count yet.
String percentOrDash(double? share) => share == null ? '–' : percent(share);

final _givenNames = RegExp(r'^\S*\.(?=\p{L}{3})', unicode: true);

/// The name of a Leader without its title or given names, for narrow places:
/// `Captain Vael, Crimson Vanguard` as `Captain Vael`, and `Ann.B.Example` as
/// `Example`.
String shortLeaderName(String name) {
  final short = name.split(',').first.trim().replaceFirst(_givenNames, '');
  return short.isEmpty ? name : short;
}

/// About how long something still takes, in words.
String timeLeftText(Duration? time) => switch (time) {
  null => 'Working out how long this takes',
  Duration(inSeconds: < 10) => 'A few seconds left',
  Duration(inSeconds: final seconds && < 90) =>
    'About ${(seconds / 10).ceil() * 10} seconds left',
  Duration(:final inSeconds) =>
    'About ${(inSeconds / 60).round()} minutes left',
};

/// A part of the simulator screen, with a heading.
class MetaSection extends StatelessWidget {
  const MetaSection({
    required this.icon,
    required this.title,
    required this.children,
    super.key,
    this.hint,
  });

  final IconData icon;
  final String title;
  final String? hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const .all(16),
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Row(
          spacing: 8,
          children: [
            Icon(icon, size: 20, color: context.colors.brand),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: context.texts.name),
              ),
            ),
          ],
        ),
        if (hint case final hint?) Text(hint, style: context.texts.small),
        ...children,
      ],
    ),
  );
}

/// A button that stays as wide as its text, with a name for tests.
class MetaButton extends StatelessWidget {
  const MetaButton({
    required this.name,
    required this.label,
    required this.icon,
    required this.onPressed,
    super.key,
    this.isMain = false,
  });

  /// Key and identifier.
  final String name;
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool isMain;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: name,
    child: isMain
        ? RealmButton(
            key: ValueKey(name),
            onPressed: onPressed,
            icon: Icon(icon),
            child: Text(label),
          )
        : RealmButton.outline(
            key: ValueKey(name),
            onPressed: onPressed,
            icon: Icon(icon),
            child: Text(label),
          ),
  );
}
