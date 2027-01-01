import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'features.dart';

/// Opens the list of everything that the app can do, in the [words] of the
/// cards.
Future<void> showFeaturesPage(
  BuildContext context, {
  required GameWords words,
}) => showRealmPage(
  context: context,
  canDismiss: true,
  builder: (_) => _FeaturesPage(words: words),
);

class const _FeaturesPage({required final GameWords words})
    extends StatefulWidget {
  @override
  State<_FeaturesPage> createState() => _FeaturesPageState();
}

class _FeaturesPageState extends State<_FeaturesPage> {
  /// `null` until the list is there.
  List<FeatureGroup>? _groups;
  bool _hasFailed = false;
  String _search = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_groups == null) unawaited(_load(DefaultAssetBundle.of(context)));
  }

  Future<void> _load(AssetBundle bundle) async {
    List<FeatureGroup>? groups;
    try {
      groups = AppFeatures.parse(
        await bundle.loadString(AppFeatures.asset),
        words: widget.words,
      );
    } on Object {
      groups = null;
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _hasFailed = groups == null;
    });
  }

  @override
  Widget build(BuildContext context) => RealmPage(
    key: const ValueKey('corsair_features_page'),
    topBar: RealmTopBar(
      leading: named(
        'corsair_features_back',
        (key) => RealmBackButton(key: key),
      ),
      title: const Text('Everything You Can Do'),
    ),
    child: switch (_groups) {
      final groups? => _list(context, AppFeatures.find(groups, _search)),
      null when _hasFailed => const Center(
        child: Text('The list could not be opened.'),
      ),
      null => const Center(child: RealmSpinner()),
    },
  );

  Widget _list(BuildContext context, List<FeatureGroup> groups) {
    // Each card has a group and its parts.
    final cards = <List<FeatureGroup>>[];
    for (final group in groups) {
      if (group.isPart && cards.isNotEmpty) {
        cards.last.add(group);
      } else {
        cards.add([group]);
      }
    }
    return LayoutBuilder(
      builder: (context, box) {
        final isWide =
            box.maxWidth >=
            840 * MediaQuery.textScalerOf(context).scale(10) / 10;
        return SingleChildScrollView(
          padding: EdgeInsets.all(isWide ? 24 : 16),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWide ? 1200 : 640),
              child: Column(
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: [
                  Semantics(
                    label: 'Search',
                    identifier: 'corsair_features_search',
                    child: RealmTextField(
                      key: const ValueKey('corsair_features_search'),
                      hint: 'Search, such as "wheel" or "replay"',
                      prefix: const Icon(RealmIcons.search),
                      onChanged: (text) => setState(() => _search = text),
                    ),
                  ),
                  if (cards.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Nothing found.', textAlign: .center),
                    )
                  else if (isWide)
                    _columns(cards)
                  else
                    for (final card in cards) _Card(groups: card),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// [cards] in two columns of about the same height, each in its order.
  Widget _columns(List<List<FeatureGroup>> cards) {
    final columns = [<Widget>[], <Widget>[]];
    final heights = [0, 0];
    for (final card in cards) {
      final shorter = heights[1] < heights[0] ? 1 : 0;
      columns[shorter].add(_Card(groups: card));
      heights[shorter] += card.fold(
        2,
        (sum, group) => sum + 1 + group.features.length,
      );
    }
    return Row(
      crossAxisAlignment: .start,
      spacing: 24,
      children: [
        for (final column in columns)
          Expanded(
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: column,
            ),
          ),
      ],
    );
  }
}

/// A group and its parts.
class const _Card({required final List<FeatureGroup> groups})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return RealmCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          for (final (index, group) in groups.indexed) ...[
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
              child: Semantics(
                header: true,
                child: Text(
                  group.title,
                  style: index == 0 ? texts.title : texts.label,
                ),
              ),
            ),
            if (group.about.isNotEmpty) Text(group.about),
            for (final feature in group.features)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${feature.name}: ',
                      style: const TextStyle(fontWeight: .w700),
                    ),
                    TextSpan(text: feature.text),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
