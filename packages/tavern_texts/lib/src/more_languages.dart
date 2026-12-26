import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import 'language_strings.dart';

/// Buttons for the languages that a form does not show yet. Nothing once it
/// shows all of them.
class MoreLanguages extends StatelessWidget {
  /// Creates the buttons for all languages but those in [shown].
  const MoreLanguages({
    required this.prefix,
    required this.shown,
    required this.onAdd,
    super.key,
  });

  /// Starts the identifiers of the buttons, such as `tavern_menu_admin`.
  final String prefix;

  /// The languages that have their fields already.
  final Set<GuestLanguage> shown;

  /// Called with the language that someone wants to enter.
  final ValueChanged<GuestLanguage> onAdd;

  @override
  Widget build(BuildContext context) {
    final others = GuestLanguage.values.where((l) => !shown.contains(l));
    if (others.isEmpty) {
      return const SizedBox.shrink();
    }
    final strings = LanguageStrings.of(context);
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(
          strings.moreLanguages,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final language in others)
              Semantics(
                identifier: '${prefix}_add_${language.name}',
                child: ActionChip(
                  key: ValueKey('${prefix}_add_${language.name}'),
                  avatar: const Icon(Icons.add),
                  label: Text(strings.add(language)),
                  onPressed: () => onAdd(language),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
