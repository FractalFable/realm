import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'fiscal_setup_strings.dart';

/// The name of each of [entries] by its id. With the id if others have the same
/// name, because the choice decides about the tax.
Map<String, String> tillLabels(List<TillEntryDto> entries) {
  final counts = <String, int>{};
  for (final TillEntryDto(:name) in entries) {
    counts.update(_plain(name), (count) => count + 1, ifAbsent: () => 1);
  }
  return {
    for (final TillEntryDto(:id, :name) in entries)
      id: counts[_plain(name)] == 1 ? name : '$name ($id)',
  };
}

String _plain(String name) => name.trim().toLowerCase();

/// Lets an admin find one of [articles] by its name. Returns its id in a
/// record, a record with `null` for none, or `null` after cancelling.
Future<({String? id})?> chooseArticle(
  BuildContext context, {
  required String itemName,
  required Map<String, String> articles,
}) => showRealmDialog(
  context: context,
  builder: (_) => _ArticleDialog(itemName, articles),
);

class _ArticleDialog extends StatefulWidget {
  const _ArticleDialog(this.itemName, this.articles);

  final String itemName;
  final Map<String, String> articles;

  @override
  State<_ArticleDialog> createState() => _ArticleDialogState();
}

class _ArticleDialogState extends State<_ArticleDialog> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final strings = FiscalSetupStrings.of(context);
    final found = [
      for (final MapEntry(key: id, value: name) in widget.articles.entries)
        if (name.toLowerCase().contains(_search)) (id: id, name: name),
    ];
    return RealmDialog(
      title: Text('${strings.choose}: ${widget.itemName}'),
      scrolls: false,
      fillsWidth: true,
      content: SizedBox(
        width: 480,
        height: 480,
        child: Column(
          children: [
            Semantics(
              identifier: 'tavern_fiscal_search',
              child: RealmTextField(
                key: const ValueKey('tavern_fiscal_search'),
                autofocus: true,
                label: strings.search,
                onChanged: (text) =>
                    setState(() => _search = text.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: found.length,
                itemBuilder: (context, index) {
                  final (:id, :name) = found[index];
                  return Semantics(
                    identifier: 'tavern_fiscal_article_$id',
                    child: RealmTile(
                      key: ValueKey('tavern_fiscal_article_$id'),
                      title: Text(name),
                      onPressed: () => Navigator.pop(context, (id: id)),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        Semantics(
          identifier: 'tavern_fiscal_no_article',
          child: RealmButton.quiet(
            key: const ValueKey('tavern_fiscal_no_article'),
            onPressed: () => Navigator.pop(context, (id: null)),
            child: Text(strings.none),
          ),
        ),
        Semantics(
          identifier: 'tavern_fiscal_cancel',
          child: RealmButton.quiet(
            key: const ValueKey('tavern_fiscal_cancel'),
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
        ),
      ],
    );
  }
}
