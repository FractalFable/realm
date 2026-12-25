import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'menu_admin_strings.dart';

/// Asks whether to delete [name], after saying in [text] what that does.
Future<bool> confirmDelete(
  BuildContext context, {
  required String name,
  required String text,
}) async {
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) {
      final strings = MenuAdminStrings.of(context);
      return AlertDialog(
        key: const ValueKey('tavern_menu_admin_delete_dialog'),
        scrollable: true,
        title: Text('${strings.delete}: $name'),
        content: Text(text),
        actions: [
          Semantics(
            identifier: 'tavern_menu_admin_cancel_button',
            child: TextButton(
              key: const ValueKey('tavern_menu_admin_cancel_button'),
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_menu_admin_confirm_button',
            child: FilledButton(
              key: const ValueKey('tavern_menu_admin_confirm_button'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.delete),
            ),
          ),
        ],
      );
    },
  );
  return isSure ?? false;
}

/// A form in a dialog. It stays open until the server has saved it, so that a
/// lost connection loses nobody's typing.
class SaveDialog extends StatefulWidget {
  /// Creates a dialog with [fields].
  const SaveDialog({
    required this.title,
    required this.fields,
    required this.send,
    super.key,
  });

  /// What the form does.
  final String title;

  /// The form itself.
  final List<Widget> fields;

  /// Sends the form, which is valid now.
  final Future<ApiResult<void>> Function() send;

  @override
  State<SaveDialog> createState() => _SaveDialogState();
}

class _SaveDialogState extends State<SaveDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _isBusy = false;
  ApiError? _error;

  Future<void> _save() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final result = await widget.send();
    if (!mounted) {
      return;
    }
    if (result.isOk) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _error = result.errorOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final error = _error;
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_menu_admin_save_dialog'),
        scrollable: true,
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _formKey,
            child: AbsorbPointer(
              absorbing: _isBusy,
              child: Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                spacing: 16,
                children: [
                  ...widget.fields,
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        strings.explain(error),
                        key: const ValueKey('tavern_menu_admin_error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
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
            identifier: 'tavern_menu_admin_save_button',
            child: FilledButton(
              key: const ValueKey('tavern_menu_admin_save_button'),
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }
}

/// The languages that a form shows for a text on [menu]: English and Slovenian,
/// and those that the menu already uses, so that nobody forgets one of them.
Set<GuestLanguage> languagesOf(MenuDto menu) {
  final used = {
    for (final category in menu.categories) ...[
      category.name,
      for (final item in category.items) ...[item.name, ?item.description],
    ],
    for (final group in menu.optionGroups) ...[
      group.name,
      for (final option in group.options) option.name,
    ],
  }.expand((text) => text.translations.keys).toSet();
  return {
    for (final language in GuestLanguage.values)
      if (language == .en || language == .sl || used.contains(language.name))
        language,
  };
}

/// Buttons for the languages that a form does not show yet.
class MoreLanguages extends StatelessWidget {
  /// Creates the buttons for all languages but those in [shown].
  const MoreLanguages({required this.shown, required this.onAdd, super.key});

  /// The languages that have their fields already.
  final Set<GuestLanguage> shown;

  /// Called with the language that someone wants to enter.
  final ValueChanged<GuestLanguage> onAdd;

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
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
            for (final language in GuestLanguage.values)
              if (!shown.contains(language))
                Semantics(
                  identifier: 'tavern_menu_admin_add_${language.name}',
                  child: ActionChip(
                    key: ValueKey('tavern_menu_admin_add_${language.name}'),
                    avatar: const Icon(Icons.add),
                    label: Text(strings.addLanguage(language)),
                    onPressed: () => onAdd(language),
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

/// A text in every [GuestLanguage], while someone edits it.
class TextEditors {
  /// Starts with [text].
  TextEditors(LocalizedText? text)
    : _others = {...?text?.translations}
        ..removeWhere(
          (key, _) => GuestLanguage.values.asNameMap().containsKey(key),
        ),
      byLanguage = {
        for (final language in GuestLanguage.values)
          language: TextEditingController(
            text: text?.translations[language.name],
          ),
      };

  /// Languages that no form shows, such as from an import. They stay.
  final Map<String, String> _others;

  /// The controller for each language.
  final Map<GuestLanguage, TextEditingController> byLanguage;

  /// The text now, or `null` if there is none in any language.
  LocalizedText? get value {
    final translations = {
      for (final MapEntry(:key, value: controller) in byLanguage.entries)
        if (controller.text.trim() case final text when text.isNotEmpty)
          key.name: text,
      ..._others,
    };
    return translations.isEmpty ? null : LocalizedText(translations);
  }

  /// Releases the controllers.
  void dispose() {
    for (final controller in byLanguage.values) {
      controller.dispose();
    }
  }
}

/// The fields for a name in each of [languages], which needs at least one. A form
/// with more than one name tells them apart by [prefix].
List<Widget> nameFields(
  MenuAdminStrings strings,
  TextEditors name, {
  required Set<GuestLanguage> languages,
  String prefix = '',
}) => [
  for (final language in GuestLanguage.values.where(languages.contains))
    MenuTextField(
      id: '${prefix}name_${language.name}',
      label: strings.nameIn(language),
      controller: name.byLanguage[language]!,
      validator: (text) => switch (name.value) {
        null => strings.oneName,
        _ when text.trim().isEmpty => null,
        _ when !isMenuName(LocalizedText({language.name: text})) =>
          strings.invalidName,
        _ => null,
      },
    ),
];

/// The currency of a form: that of the menu, or one to enter while the menu has
/// no prices.
class CurrencyEditor {
  /// Starts with the currency of the menu, if it has one.
  CurrencyEditor(this.menuCurrency)
    : _typed = TextEditingController(text: menuCurrency ?? 'EUR');

  /// What every price on the menu is in, or `null` if there is none yet.
  final String? menuCurrency;

  final TextEditingController _typed;

  String? get _code {
    if (menuCurrency case final code?) {
      return code; // Also an old one, such as from an import.
    }
    final code = _typed.text.trim().toUpperCase();
    return Money.isCurrency(code) ? code : null;
  }

  // The field for the currency shows the error if there is one.
  String get _codeOrDefault => _code ?? 'EUR';

  /// The price in [text], or `null` if it is none.
  Money? parse(String text) =>
      Money.tryParse(text, currencyCode: _codeOrDefault);

  /// The field for the currency, unless the menu decides it.
  List<Widget> field(MenuAdminStrings strings) => [
    if (menuCurrency == null)
      MenuTextField(
        id: 'currency',
        label: strings.currency,
        controller: _typed,
        validator: (_) => _code == null ? strings.invalidCurrency : null,
      ),
  ];

  /// A field for a price in this currency.
  Widget priceField(
    MenuAdminStrings strings, {
    required String id,
    required String label,
    required TextEditingController controller,
  }) => MenuTextField(
    id: id,
    label: label,
    controller: controller,
    suffix: menuCurrency,
    keyboardType: const .numberWithOptions(decimal: true),
    validator: (text) => switch (parse(text)) {
      final price? when isMenuPrice(price.minorUnits) => null,
      _ => '${strings.invalidPrice} ${_example(strings)}.',
    },
  );

  String _example(MenuAdminStrings strings) {
    final digits = Money(
      minorUnits: 0,
      currencyCode: _codeOrDefault,
    ).decimalDigits;
    return strings.typedPrice(
      Money(
        minorUnits: int.parse('4'.padRight(digits + 1, '5')),
        currencyCode: _codeOrDefault,
      ),
    );
  }

  /// Releases the controller.
  void dispose() => _typed.dispose();
}

/// Chips for the allergens. It changes [chosen] itself.
class AllergenChoice extends StatefulWidget {
  /// Creates the chips. A form with more than one tells them apart by [prefix].
  const AllergenChoice({required this.chosen, this.prefix = '', super.key});

  /// The allergens that are chosen now.
  final Set<Allergen> chosen;

  /// Starts the end of every key and identifier.
  final String prefix;

  @override
  State<AllergenChoice> createState() => _AllergenChoiceState();
}

class _AllergenChoiceState extends State<AllergenChoice> {
  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final AllergenChoice(:chosen, :prefix) = widget;
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(strings.allergens, style: textTheme.titleSmall),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final allergen in Allergen.values)
              Semantics(
                identifier:
                    'tavern_menu_admin_${prefix}allergen_${allergen.name}',
                child: FilterChip(
                  key: ValueKey(
                    'tavern_menu_admin_${prefix}allergen_${allergen.name}',
                  ),
                  label: Text(allergen.label.resolve(strings.name)),
                  selected: chosen.contains(allergen),
                  onSelected: (isSelected) => setState(
                    () => isSelected
                        ? chosen.add(allergen)
                        : chosen.remove(allergen),
                  ),
                ),
              ),
          ],
        ),
        if (chosen.isEmpty)
          Text(strings.noAllergens, style: textTheme.bodySmall),
      ],
    );
  }
}

/// A labelled text field with an identifier for tests.
class MenuTextField extends StatelessWidget {
  /// Creates a field that shows what [validator] says.
  const MenuTextField({
    required this.id,
    required this.label,
    required this.controller,
    required this.validator,
    this.maxLines = 1,
    this.keyboardType,
    this.suffix,
    super.key,
  });

  /// Ends the key and the identifier.
  final String id;

  /// What to enter.
  final String label;

  /// Holds the text.
  final TextEditingController controller;

  /// Says what is wrong with a text, if anything.
  final String? Function(String text) validator;

  /// How tall it can grow.
  final int maxLines;

  /// Which keyboard to show.
  final TextInputType? keyboardType;

  /// Shown behind the text.
  final String? suffix;

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: 'tavern_menu_admin_${id}_field',
    child: TextFormField(
      key: ValueKey('tavern_menu_admin_${id}_field'),
      controller: controller,
      minLines: 1,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textCapitalization: .sentences,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        suffixText: suffix,
        errorMaxLines: 3,
      ),
      validator: (text) => validator(text ?? ''),
    ),
  );
}

/// Sends the name of a category, and who makes the items in it.
typedef SendCategory = Future<ApiResult<void>> Function(
  LocalizedText name,
  PrepStation station,
);

/// Asks for the details of a category, and saves them with [send].
Future<void> editMenuCategory(
  BuildContext context, {
  required String title,
  required MenuDto menu,
  required SendCategory send,
  MenuCategoryDto? current,
}) => showDialog(
  context: context,
  barrierDismissible: false, // A stray tap would lose what is typed.
  builder: (_) =>
      _CategoryDialog(title: title, menu: menu, current: current, send: send),
);

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({
    required this.title,
    required this.menu,
    required this.current,
    required this.send,
  });

  final String title;
  final MenuDto menu;
  final MenuCategoryDto? current;
  final SendCategory send;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _languages = languagesOf(widget.menu);
  late final _name = TextEditors(widget.current?.name);
  late PrepStation _station = widget.current?.station ?? .bar;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    return SaveDialog(
      title: widget.title,
      fields: [
        ...nameFields(strings, _name, languages: _languages),
        if (_languages.length < GuestLanguage.values.length)
          MoreLanguages(
            shown: _languages,
            onAdd: (language) => setState(() => _languages.add(language)),
          ),
        Semantics(
          identifier: 'tavern_menu_admin_station_field',
          child: DropdownButtonFormField<PrepStation>(
            key: const ValueKey('tavern_menu_admin_station_field'),
            initialValue: _station,
            isExpanded: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: strings.station,
            ),
            items: [
              for (final station in PrepStation.values)
                DropdownMenuItem(
                  value: station,
                  child: Semantics(
                    identifier: 'tavern_menu_admin_station_${station.name}',
                    child: Text(switch (station) {
                      .bar => strings.bar,
                      .kitchen => strings.kitchen,
                    }),
                  ),
                ),
            ],
            onChanged: (station) => _station = station ?? _station,
          ),
        ),
      ],
      send: () => widget.send(_name.value!, _station),
    );
  }
}
