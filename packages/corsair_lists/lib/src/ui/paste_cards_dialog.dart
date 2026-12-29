import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../card_text.dart';
import '../cubit/card_lists_cubit.dart';
import '../cubit/card_lists_state.dart';

/// Lets the player enter all cards they own at once, as text.
///
/// Expects a [CardListsCubit] above [context].
Future<void> showPasteCardsDialog(
  BuildContext context, {
  required CardCatalog catalog,
}) {
  final cubit = context.read<CardListsCubit>();
  return showRealmDialog<void>(
    context: context,
    // A tap beside it must not lose the text.
    canDismiss: false,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: _PasteCardsDialog(catalog: catalog),
    ),
  );
}

class _PasteCardsDialog extends StatefulWidget {
  const _PasteCardsDialog({required this.catalog});

  final CardCatalog catalog;

  @override
  State<_PasteCardsDialog> createState() => _PasteCardsDialogState();
}

class _PasteCardsDialogState extends State<_PasteCardsDialog> {
  static const _mostUnread = 8;

  final _text = TextEditingController();
  bool _replaces = false;

  /// What was read last, and from what, because a long list takes a moment.
  (String, CardLists, CardText)? _last;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  CardText _read(CardLists lists) {
    if (_last case (final text, final from, final read)
        when text == _text.text && identical(from, lists)) {
      return read;
    }
    final read = readCardText(
      _text.text,
      catalog: widget.catalog,
      lists: lists,
    );
    _last = (_text.text, lists, read);
    return read;
  }

  Future<void> _save(Map<String, int> copies, {required bool replaces}) async {
    final cubit = context.read<CardListsCubit>();
    final toasts = RealmToasts.of(context);
    Navigator.of(context).pop();
    await cubit.enterOwned(copies, replaces: replaces);
    toasts.show(switch (cubit.state) {
      CardListsReady(:final problem?) => 'Not everything was saved. $problem',
      CardListsReady() => 'Your cards are on the list.',
      CardListsLoading() ||
      CardListsFailure() => 'Not everything was saved. Check your list.',
    });
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<CardListsCubit, CardListsState>(
        builder: (context, state) {
          final lists = switch (state) {
            CardListsReady(:final lists) => lists,
            CardListsLoading() || CardListsFailure() => null,
          };
          final read = lists == null ? CardText() : _read(lists);
          final hasOwned =
              lists != null && lists.counts.values.any((c) => c.owned > 0);
          final replaces = _replaces && hasOwned;
          final after = lists?.withCounts(
            ownedCounts(lists, read.copies, replaces: replaces),
          );
          final isTooLong =
              after != null && after.counts.length > maxListedCards;
          return RealmDialog(
            key: const ValueKey('corsair_lists_paste_dialog'),
            title: const Text('Paste Your Cards'),
            content: Column(
              crossAxisAlignment: .stretch,
              spacing: 12,
              children: [
                const Text(
                  'One card in each line, with its number and how many you '
                  'own. A table from a spreadsheet or another app works too.',
                ),
                Semantics(
                  identifier: 'corsair_lists_paste_field',
                  child: RealmTextField(
                    key: const ValueKey('corsair_lists_paste_field'),
                    controller: _text,
                    label: 'Your cards',
                    hint: '4 EX01-001\n2 EX01-002',
                    minLines: 5,
                    maxLines: 10,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (hasOwned)
                  RealmSegments<bool>(
                    segments: [
                      for (final (value, name, label) in const [
                        (false, 'add', 'Add to my cards'),
                        (true, 'replace', 'Replace my cards'),
                      ])
                        RealmSegment(
                          value: value,
                          key: ValueKey('corsair_lists_paste_$name'),
                          identifier: 'corsair_lists_paste_$name',
                          child: Text(label),
                        ),
                    ],
                    selected: _replaces,
                    onSelected: (value) => setState(() => _replaces = value),
                  ),
                if (lists == null)
                  const Text('Your lists are not loaded right now.')
                else if (_text.text.trim().isNotEmpty) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _summary(lists, after!, read, replaces: replaces),
                      key: const ValueKey('corsair_lists_paste_summary'),
                      style: context.texts.name,
                    ),
                  ),
                  if (isTooLong)
                    Text(
                      'Your lists can hold at most $maxListedCards cards.',
                      style: TextStyle(color: context.colors.danger),
                    ),
                  if (read.unread.isNotEmpty)
                    _unread(context, read.unread, replaces: replaces),
                ],
              ],
            ),
            actions: [
              Semantics(
                identifier: 'corsair_lists_paste_cancel',
                child: RealmButton.quiet(
                  key: const ValueKey('corsair_lists_paste_cancel'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ),
              Semantics(
                identifier: 'corsair_lists_paste_save',
                child: RealmButton(
                  key: const ValueKey('corsair_lists_paste_save'),
                  onPressed: read.copies.isEmpty || isTooLong
                      ? null
                      : () => unawaited(_save(read.copies, replaces: replaces)),
                  child: Text(replaces ? 'Replace' : 'Add'),
                ),
              ),
            ],
          );
        },
      );

  static String _summary(
    CardLists before,
    CardLists after,
    CardText read, {
    required bool replaces,
  }) {
    if (read.copies.isEmpty) {
      return 'No cards found yet.';
    }
    final gone = before.counts.entries
        .where((e) => e.value.owned > 0 && after[e.key].owned == 0)
        .length;
    return [
      'Found ${_copies(read.copies.values)}.',
      if (gone == 1)
        '1 card that you own now was not found and will be removed.'
      else if (gone > 1)
        '$gone cards that you own now were not found and will be removed.',
      if (!replaces && before.counts.values.any((c) => c.owned > 0))
        'You will then own ${_copies(after.counts.values.map((c) => c.owned))}.',
    ].join(' ');
  }

  static String _copies(Iterable<int> counts) {
    final owned = counts.where((n) => n > 0);
    final copies = owned.fold(0, (sum, n) => sum + n);
    return '$copies ${copies == 1 ? 'copy' : 'copies'} of '
        '${owned.length} ${owned.length == 1 ? 'card' : 'cards'}';
  }

  Widget _unread(
    BuildContext context,
    List<UnreadLine> lines, {
    required bool replaces,
  }) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final style = texts.small.copyWith(color: colors.onEmberSoft);
    final more = lines.length - _mostUnread;
    return Container(
      key: const ValueKey('corsair_lists_paste_unread'),
      padding: const .symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.emberSoft,
        borderRadius: Leaf.small,
      ),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 4,
        children: [
          Text(
            lines.length == 1
                ? '1 line is left out:'
                : '${lines.length} lines are left out:',
            style: texts.label.copyWith(color: colors.onEmberSoft),
          ),
          for (final (:number, :text, :reason) in lines.take(_mostUnread))
            Text(
              'Line $number, ${reason.text}: $text',
              maxLines: 3,
              overflow: .ellipsis,
              style: style,
            ),
          if (more > 0) Text('And $more more.', style: style),
          if (replaces)
            Text(
              'If you own cards of these lines, correct them first. Otherwise '
              'their copies go off your list.',
              style: texts.label.copyWith(color: colors.onEmberSoft),
            ),
        ],
      ),
    );
  }
}
