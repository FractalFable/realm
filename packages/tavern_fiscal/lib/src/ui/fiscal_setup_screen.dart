import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/fiscal_setup_cubit.dart';
import 'article_dialog.dart';
import 'fiscal_setup_strings.dart';
import 'fiscal_strings.dart';

/// Lets an admin connect the menu to the till, and turn the till on.
///
/// Needs a [FiscalSetupCubit] above it.
class FiscalSetupScreen extends StatelessWidget {
  /// Creates the screen.
  const FiscalSetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final common = FiscalStrings.of(context);
    final cubit = context.watch<FiscalSetupCubit>();
    return switch (cubit.state) {
      FiscalSetupLoading() => Center(
        child: CircularProgressIndicator(semanticsLabel: common.loading),
      ),
      FiscalSetupFailure(:final error) => Center(
        child: Column(
          mainAxisSize: .min,
          spacing: 16,
          children: [
            Text(common.explain(error), textAlign: .center),
            _Reload(common.tryAgain, onPressed: cubit.load),
          ],
        ),
      ),
      final FiscalSetupReady ready => _Setup(ready),
    };
  }
}

class _Reload extends StatelessWidget {
  const _Reload(this.label, {required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_fiscal_reload',
    child: FilledButton.tonal(
      key: const ValueKey('tavern_fiscal_reload'),
      onPressed: onPressed,
      child: Text(label),
    ),
  );
}

class _Setup extends StatelessWidget {
  const _Setup(this.ready);

  final FiscalSetupReady ready;

  @override
  Widget build(BuildContext context) {
    final strings = FiscalSetupStrings.of(context);
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final cubit = context.read<FiscalSetupCubit>();
    final FiscalSetupReady(:setup, :draft, :isBusy, :hasPaymentMethods) = ready;
    final missing = {for (final item in ready.withoutArticle) item.id};
    final canChoose = setup.problem == null && !isBusy;
    final parts = [
      Semantics(
        header: true,
        child: Text(strings.title, style: textTheme.headlineSmall),
      ),
      Text(strings.intro),
      if (setup.lastSalesDay case final day?)
        Text(
          strings.lastSalesDay(day),
          key: const ValueKey('tavern_fiscal_last_sales'),
        ),
      if (setup.problem case final problem?) ...[
        Text(
          problem == .credentials ? strings.noKey : strings.noTill,
          key: const ValueKey('tavern_fiscal_problem'),
          style: TextStyle(color: colorScheme.error),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _Reload(
            strings.reload,
            onPressed: isBusy ? null : () => _askAgain(context),
          ),
        ),
      ],
      _method(
        context,
        'cash',
        strings.cash,
        draft.cashMethodId,
        (id) => cubit.setCash(id!),
      ),
      _method(
        context,
        'card',
        strings.card,
        draft.cardMethodId,
        (id) => cubit.setCard(id!),
      ),
      if (draft.cashMethodId case final cash? when cash == draft.cardMethodId)
        Text(
          strings.sameMethod,
          key: const ValueKey('tavern_fiscal_same_method'),
          style: TextStyle(color: colorScheme.error),
        ),
      _method(
        context,
        'online',
        strings.online,
        draft.onlineMethodId,
        cubit.setOnline,
        none: strings.notChosen,
      ),
      if (draft.cashMethodId case final cash? when cash == draft.onlineMethodId)
        Text(
          strings.onlineIsCash,
          key: const ValueKey('tavern_fiscal_online_is_cash'),
          style: TextStyle(color: colorScheme.error),
        ),
      Text(strings.onlineHelp),
      Semantics(
        identifier: 'tavern_fiscal_on',
        child: SwitchListTile(
          key: const ValueKey('tavern_fiscal_on'),
          contentPadding: .zero,
          title: Text(strings.isOn),
          subtitle: Text(
            hasPaymentMethods ? strings.isOnHelp : strings.needsMethods,
          ),
          value: draft.isOn,
          // Turning it off always works.
          onChanged: (hasPaymentMethods || draft.isOn) && !isBusy
              ? (isOn) => cubit.setOn(isOn: isOn)
              : null,
        ),
      ),
      if (ready.isUncertain)
        Semantics(
          liveRegion: true,
          child: Text(
            strings.uncertain,
            key: const ValueKey('tavern_fiscal_uncertain'),
            style: TextStyle(color: colorScheme.error),
          ),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          identifier: 'tavern_fiscal_save',
          child: FilledButton(
            key: const ValueKey('tavern_fiscal_save'),
            onPressed: ready.isChanged && !isBusy ? () => _save(context) : null,
            child: Text(strings.save),
          ),
        ),
      ),
      Semantics(
        header: true,
        child: Text(strings.articles, style: textTheme.titleMedium),
      ),
      Text(strings.articlesHelp),
      if (missing.isNotEmpty)
        Text(
          strings.missing(missing.length),
          key: const ValueKey('tavern_fiscal_missing'),
          style: TextStyle(color: colorScheme.error),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          identifier: 'tavern_fiscal_match',
          child: OutlinedButton(
            key: const ValueKey('tavern_fiscal_match'),
            onPressed: canChoose && missing.isNotEmpty
                ? () => _say(context, strings.matched(cubit.matchByName()))
                : null,
            child: Text(strings.match),
          ),
        ),
      ),
    ];
    final names = tillLabels(setup.articles);
    final items = [
      for (final category in ready.menu.categories) ...category.items,
    ];
    return ListView.builder(
      itemCount: parts.length + items.length,
      itemBuilder: (context, index) {
        final child = switch (index - parts.length) {
          < 0 => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: parts[index],
          ),
          final i => _item(
            context,
            items[i],
            articles: names,
            isMissing: missing.contains(items[i].id),
            canChoose: canChoose,
          ),
        };
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SizedBox(width: double.infinity, child: child),
          ),
        );
      },
    );
  }

  Widget _method(
    BuildContext context,
    String key,
    String label,
    String? chosen,
    ValueChanged<String?> onChosen, {
    String? none,
  }) {
    final gone = FiscalSetupStrings.of(context).gone;
    final methods = tillLabels(ready.setup.paymentMethods);
    final isGone = chosen != null && ready.isGone(chosen);
    return Semantics(
      identifier: 'tavern_fiscal_$key',
      child: DropdownButtonFormField<String?>(
        key: ValueKey('tavern_fiscal_$key'),
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          errorText: isGone ? gone : null,
        ),
        initialValue: chosen,
        items: [
          if (none != null) DropdownMenuItem(child: Text(none)),
          for (final MapEntry(key: id, value: name) in methods.entries)
            DropdownMenuItem(
              value: id,
              child: Semantics(
                identifier: 'tavern_fiscal_${key}_$id',
                child: Text(name),
              ),
            ),
          if (chosen != null && !methods.containsKey(chosen))
            DropdownMenuItem(value: chosen, child: Text(chosen)),
        ],
        onChanged: methods.isEmpty || ready.isBusy ? null : onChosen,
      ),
    );
  }

  Widget _item(
    BuildContext context,
    MenuItemDto item, {
    required Map<String, String> articles,
    required bool isMissing,
    required bool canChoose,
  }) {
    final strings = FiscalSetupStrings.of(context);
    final name = item.name.resolve(strings.name);
    final chosen = ready.draft.articleIds[item.id];
    return Semantics(
      identifier: 'tavern_fiscal_item_${item.id}',
      child: ListTile(
        key: ValueKey('tavern_fiscal_item_${item.id}'),
        contentPadding: .zero,
        title: Text(name),
        subtitle: Text(
          switch (chosen) {
            null => strings.noArticle,
            final id when isMissing => '${strings.gone} ($id)',
            final id => articles[id] ?? id,
          },
          style: isMissing
              ? TextStyle(color: Theme.of(context).colorScheme.error)
              : null,
        ),
        trailing: const Icon(Icons.edit_outlined),
        enabled: canChoose,
        onTap: () async {
          final cubit = context.read<FiscalSetupCubit>();
          final choice = await chooseArticle(
            context,
            itemName: name,
            articles: articles,
          );
          if (choice != null && !cubit.isClosed) {
            cubit.setArticle(item.id, choice.id);
          }
        },
      ),
    );
  }

  Future<void> _save(BuildContext context) async {
    final strings = FiscalSetupStrings.of(context);
    final cubit = context.read<FiscalSetupCubit>();
    if (ready.turnsOn && !await _confirm(context, strings)) {
      return;
    }
    final error = await cubit.save();
    if (context.mounted) {
      _say(
        context,
        error == null ? strings.saved : strings.explain(context, error),
      );
    }
  }

  static Future<void> _askAgain(BuildContext context) async {
    final error = await context.read<FiscalSetupCubit>().askAgain();
    if (error != null && context.mounted) {
      _say(context, FiscalSetupStrings.of(context).explain(context, error));
    }
  }

  static void _say(BuildContext context, String text) =>
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(text)));

  static Future<bool> _confirm(
    BuildContext context,
    FiscalSetupStrings strings,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(strings.turnOnTitle),
          content: Text(strings.turnOnText),
          actions: [
            Semantics(
              identifier: 'tavern_fiscal_cancel',
              child: TextButton(
                key: const ValueKey('tavern_fiscal_cancel'),
                onPressed: () => Navigator.pop(context, false),
                child: Text(strings.cancel),
              ),
            ),
            Semantics(
              identifier: 'tavern_fiscal_confirm',
              child: FilledButton(
                key: const ValueKey('tavern_fiscal_confirm'),
                onPressed: () => Navigator.pop(context, true),
                child: Text(strings.turnOn),
              ),
            ),
          ],
        ),
      ) ??
      false;
}
