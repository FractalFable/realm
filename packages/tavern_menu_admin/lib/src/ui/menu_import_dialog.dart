import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/menu_admin_cubit.dart';
import '../files/spreadsheet_files.dart';
import 'menu_admin_controls.dart';
import 'menu_admin_strings.dart';

/// Lets an admin take the menu out as a spreadsheet, and bring one in.
Future<void> importMenuFile(
  BuildContext context, {
  required MenuAdminCubit cubit,
  required SpreadsheetFiles files,
}) async {
  final strings = MenuAdminStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final isDone = await showDialog<bool>(
    context: context,
    barrierDismissible: false, // A stray tap would lose the chosen file.
    builder: (_) => _ImportDialog(cubit: cubit, files: files),
  );
  if (isDone ?? false) {
    say(messenger, strings.imported);
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.cubit, required this.files});

  final MenuAdminCubit cubit;
  final SpreadsheetFiles files;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  String? _fileName;

  /// What is in the file, or `null` if there is none that can be read.
  String? _text;
  bool _isWholeMenu = false;
  bool _isBusy = false;

  /// What the server says that the file would do.
  MenuImportResult? _result;

  /// What went wrong, apart from what is in [_result].
  String? _notice;

  void _download() {
    final strings = MenuAdminStrings.of(context);
    final menu = switch (widget.cubit.state) {
      MenuAdminReady(:final menu)
          when menu.categories.any((category) => category.items.isNotEmpty) =>
        menu,
      _ => _example,
    };
    widget.files.save(
      name: 'menu.csv',
      text: writeMenuCsv(
        menu,
        hasDecimalComma: strings == .sl,
        languages: GuestLanguage.values.asNameMap().keys.toSet(),
      ),
    );
  }

  Future<void> _choose() async {
    final strings = MenuAdminStrings.of(context);
    final file = await widget.files.open();
    if (file == null || !mounted) {
      return;
    }
    String? text;
    try {
      text = switch (file.bytes) {
        null => null,
        final bytes => utf8.decode(bytes),
      };
    } on FormatException {
      text = null; // Such as an Excel file, or one with old letters.
    }
    setState(() {
      _fileName = file.name;
      _text = text;
      _result = null;
      _notice = text == null ? strings.notCsv : null;
    });
    if (text != null) {
      await _send();
    }
  }

  /// Asks what the file would do, or with [accepted] does it.
  Future<void> _send({MenuImportResult? accepted}) async {
    final strings = MenuAdminStrings.of(context);
    setState(() {
      _isBusy = true;
      _notice = null;
    });
    final request = MenuImportRequest(
      text: _text!,
      isWholeMenu: _isWholeMenu,
      accepted: accepted,
    );
    final answer = await widget.cubit.change(
      (repository) => repository.importMenu(request),
    );
    if (!mounted) {
      return;
    }
    if (answer case Ok(value: MenuImportResult(isDone: true))) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context, true);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      switch (answer) {
        case Ok(:final value):
          _result = value;
          // Without changes, it was the answer to the last try that got lost.
          final isOther =
              accepted != null &&
              (value.hasChanges || value.problems.isNotEmpty);
          _notice = isOther ? strings.menuChanged : null;
        case Err(:final error):
          _notice = strings.explain(error);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final result = _result;
    final canImport =
        !_isBusy &&
        result != null &&
        result.hasChanges &&
        result.problems.isEmpty;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_menu_admin_import_dialog'),
        scrollable: true,
        title: Text(strings.importTitle),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: [
              Text(strings.importHint),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _button(
                    'download',
                    Icons.download,
                    strings.download,
                    _download,
                  ),
                  _button(
                    'choose_file',
                    Icons.upload_file,
                    strings.chooseFile,
                    () => unawaited(_choose()),
                  ),
                ],
              ),
              Semantics(
                identifier: 'tavern_menu_admin_whole_menu_switch',
                child: SwitchListTile(
                  key: const ValueKey('tavern_menu_admin_whole_menu_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(strings.wholeMenu),
                  subtitle: Text(strings.wholeMenuHint),
                  value: _isWholeMenu,
                  onChanged: _isBusy
                      ? null
                      : (value) {
                          setState(() {
                            _isWholeMenu = value;
                            _result = null; // It was about the other way.
                          });
                          if (_text != null) {
                            unawaited(_send());
                          }
                        },
                ),
              ),
              if (_fileName case final name?)
                Text(name, style: textTheme.titleMedium),
              if (_isBusy)
                LinearProgressIndicator(semanticsLabel: strings.loading),
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: .stretch,
                  spacing: 8,
                  children: [
                    if (_notice case final notice?)
                      Text(
                        notice,
                        key: const ValueKey('tavern_menu_admin_import_notice'),
                        style: TextStyle(color: colorScheme.error),
                      ),
                    if (result != null) ..._summary(strings, result),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          Semantics(
            identifier: 'tavern_menu_admin_cancel_button',
            child: TextButton(
              key: const ValueKey('tavern_menu_admin_cancel_button'),
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_menu_admin_import_confirm_button',
            child: FilledButton(
              key: const ValueKey('tavern_menu_admin_import_confirm_button'),
              onPressed: canImport
                  ? () => unawaited(_send(accepted: result))
                  : null,
              child: Text(strings.import),
            ),
          ),
        ],
      ),
    );
  }

  Widget _button(
    String id,
    IconData icon,
    String label,
    VoidCallback onPressed,
  ) => Semantics(
    identifier: 'tavern_menu_admin_${id}_button',
    child: OutlinedButton.icon(
      key: ValueKey('tavern_menu_admin_${id}_button'),
      icon: Icon(icon),
      label: Text(label),
      onPressed: _isBusy ? null : onPressed,
    ),
  );

  List<Widget> _summary(MenuAdminStrings strings, MenuImportResult result) {
    final MenuImportResult(
      :added,
      :changed,
      :removed,
      :changedCategories,
      :removedCategories,
      :problems,
    ) = result;
    if (problems.isNotEmpty) {
      final color = Theme.of(context).colorScheme.error;
      return [
        Text(strings.correctFirst, style: TextStyle(color: color)),
        for (final problem in problems) Text(strings.explainProblem(problem)),
      ];
    }
    if (!result.hasChanges) {
      return [Text(strings.nothingNew)];
    }
    Widget names(List<LocalizedText> gone) => Text(
      [for (final name in gone) name.resolve(strings.name)].join(', '),
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    );
    return [
      Text('${strings.newItems}: $added'),
      Text('${strings.changedItems}: $changed'),
      Text('${strings.removedItems}: ${removed.length}'),
      if (removed.isNotEmpty) names(removed),
      if (changedCategories > 0)
        Text('${strings.changedCategories}: $changedCategories'),
      if (removedCategories.isNotEmpty) ...[
        Text('${strings.removedCategories}: ${removedCategories.length}'),
        names(removedCategories),
      ],
      if (_isWholeMenu) Text(strings.fileOrder),
    ];
  }
}

/// Shows how a file has to look while the menu is empty.
final _example = MenuDto(
  categories: [
    MenuCategoryDto(
      id: 'example-drinks',
      name: LocalizedText(const {'en': 'Drinks', 'sl': 'Pijače'}),
      items: [
        MenuItemDto(
          id: 'example-lemonade',
          name: LocalizedText(const {'en': 'Lemonade', 'sl': 'Limonada'}),
          price: Money(minorUnits: 290, currencyCode: 'EUR'),
        ),
      ],
    ),
    MenuCategoryDto(
      id: 'example-food',
      name: LocalizedText(const {'en': 'Food', 'sl': 'Hrana'}),
      station: .kitchen,
      items: [
        MenuItemDto(
          id: 'example-toastie',
          name: LocalizedText(const {
            'en': 'Cheese toastie',
            'sl': 'Sirov toast',
          }),
          description: LocalizedText(const {
            'en': 'With pickles',
            'sl': 'S kumaricami',
          }),
          price: Money(minorUnits: 550, currencyCode: 'EUR'),
          allergens: const {.gluten, .milk},
        ),
      ],
    ),
  ],
);
