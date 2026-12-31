import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// The ways from the catalog to the player's lists and to the statistics.
class CatalogActions extends StatelessWidget {
  /// Creates [CatalogActions].
  const CatalogActions({
    required this.onOpenLists,
    required this.onOpenStatistics,
    super.key,
  });

  /// Opens the player's lists.
  final VoidCallback onOpenLists;

  /// Opens the statistics.
  final VoidCallback onOpenStatistics;

  @override
  Widget build(BuildContext context) {
    // A phone has no room for a second text beside the name of the pack.
    final isNarrow =
        MediaQuery.sizeOf(context).width <
        720 * MediaQuery.textScalerOf(context).scale(1);
    return Row(
      mainAxisSize: .min,
      spacing: 8,
      children: [
        Semantics(
          identifier: 'corsair_catalog_statistics_button',
          child: isNarrow
              ? RealmIconButton(
                  key: const ValueKey('corsair_catalog_statistics_button'),
                  tooltip: 'Card statistics',
                  onPressed: onOpenStatistics,
                  icon: const Icon(RealmIcons.chartBar),
                )
              : RealmButton.soft(
                  key: const ValueKey('corsair_catalog_statistics_button'),
                  onPressed: onOpenStatistics,
                  icon: const Icon(RealmIcons.chartBar),
                  child: const Text('Statistics'),
                ),
        ),
        Flexible(
          child: Semantics(
            identifier: 'corsair_catalog_lists_button',
            child: RealmButton.soft(
              key: const ValueKey('corsair_catalog_lists_button'),
              onPressed: onOpenLists,
              icon: const Icon(RealmIcons.listChecks),
              child: const Text('My Lists'),
            ),
          ),
        ),
      ],
    );
  }
}
