import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

import 'hours_fields.dart';
import 'menu_admin_strings.dart';
import 'serving_hours_strings.dart';

/// Asks whether to delete [name], after saying in [text] what that does.
Future<bool> confirmDelete(
  BuildContext context, {
  required String name,
  required String text,
}) async {
  final isSure = await showRealmDialog<bool>(
    context: context,
    builder: (context) {
      final strings = MenuAdminStrings.of(context);
      return RealmDialog(
        key: const ValueKey('tavern_menu_admin_delete_dialog'),
        title: Text('${strings.delete}: $name'),
        content: Text(text),
        actions: [
          Semantics(
            identifier: 'tavern_menu_admin_cancel_button',
            child: RealmButton.quiet(
              key: const ValueKey('tavern_menu_admin_cancel_button'),
              onPressed: () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_menu_admin_confirm_button',
            child: RealmButton(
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
    this.explain,
    super.key,
  });

  /// Says more about an error than the menu's own texts do, or `null`.
  final String? Function(ApiError error)? explain;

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
      child: RealmDialog(
        key: const ValueKey('tavern_menu_admin_save_dialog'),
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _formKey,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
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
                          widget.explain?.call(error) ?? strings.explain(error),
                          key: const ValueKey('tavern_menu_admin_error'),
                          style: TextStyle(color: context.colors.danger),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          Semantics(
            identifier: 'tavern_menu_admin_cancel_button',
            child: RealmButton.quiet(
              key: const ValueKey('tavern_menu_admin_cancel_button'),
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          Semantics(
            identifier: 'tavern_menu_admin_save_button',
            child: RealmButton(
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

/// The languages that a form shows for a text on [menu].
Set<GuestLanguage> menuLanguages(MenuDto menu) => languagesOf([
  for (final category in menu.categories) ...[
    category.name,
    for (final item in category.items) ...[item.name, ?item.description],
  ],
  for (final group in menu.optionGroups) ...[
    group.name,
    for (final option in group.options) option.name,
  ],
]);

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
    final texts = context.texts;
    final AllergenChoice(:chosen, :prefix) = widget;
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(strings.allergens, style: texts.name),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final allergen in Allergen.values)
              Semantics(
                identifier:
                    'tavern_menu_admin_${prefix}allergen_${allergen.name}',
                child: RealmChip(
                  key: ValueKey(
                    'tavern_menu_admin_${prefix}allergen_${allergen.name}',
                  ),
                  selected: chosen.contains(allergen),
                  onSelected: (isSelected) => setState(
                    () => isSelected
                        ? chosen.add(allergen)
                        : chosen.remove(allergen),
                  ),
                  child: Text(allergen.label.resolve(strings.name)),
                ),
              ),
          ],
        ),
        if (chosen.isEmpty) Text(strings.noAllergens, style: texts.small),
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
    this.onChanged,
    super.key,
  });

  /// Called after every change of the text.
  final VoidCallback? onChanged;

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
    child: RealmTextField(
      key: ValueKey('tavern_menu_admin_${id}_field'),
      controller: controller,
      minLines: 1,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textCapitalization: .sentences,
      label: label,
      suffix: switch (suffix) {
        final suffix? => Text(suffix),
        null => null,
      },
      onChanged: (_) => onChanged?.call(),
      validator: (text) => validator(text ?? ''),
    ),
  );
}

/// Sends the name of a category, who makes the items in it, and when guests can
/// order them, or `null` if that is as before.
typedef SendCategory = Future<ApiResult<void>> Function(
  LocalizedText name,
  PrepStation station,
  List<WeeklyHoursDto>? hours,
);

/// Asks for the details of a category, and saves them with [send].
Future<void> editMenuCategory(
  BuildContext context, {
  required String title,
  required MenuDto menu,
  required SendCategory send,
  MenuCategoryDto? current,
}) => showRealmDialog(
  context: context,
  canDismiss: false, // A stray tap would lose what is typed.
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
  late final _languages = menuLanguages(widget.menu);
  late final _name = TextEditors(widget.current?.name);
  late PrepStation _station = widget.current?.station ?? .bar;
  late final _hours = [
    for (final hours in widget.current?.hours ?? const <WeeklyHoursDto>[])
      HoursEditor(hours),
  ];

  /// They stay until the form closes, because their fields use them until they
  /// are gone from the screen.
  final _removed = <HoursEditor>[];

  @override
  void dispose() {
    _name.dispose();
    for (final hours in [..._hours, ..._removed]) {
      hours.dispose();
    }
    super.dispose();
  }

  Future<ApiResult<void>> _send() {
    final hours = [for (final editor in _hours) editor.value];
    // Somebody else may have changed them since this form is open.
    final isSame = listEquals(hours, widget.current?.hours ?? const []);
    return widget.send(_name.value!, _station, isSame ? null : hours);
  }

  @override
  Widget build(BuildContext context) {
    final strings = MenuAdminStrings.of(context);
    final serving = ServingHoursStrings.of(context);
    return SaveDialog(
      title: widget.title,
      explain: serving.explain,
      fields: [
        ...nameFields(strings, _name, languages: _languages),
        MoreLanguages(
          prefix: 'tavern_menu_admin',
          shown: _languages,
          onAdd: (language) => setState(() => _languages.add(language)),
        ),
        Semantics(
          identifier: 'tavern_menu_admin_station_field',
          child: RealmSelect<PrepStation>(
            key: const ValueKey('tavern_menu_admin_station_field'),
            value: _station,
            label: strings.station,
            options: [
              for (final station in PrepStation.values)
                RealmOption(
                  value: station,
                  identifier: 'tavern_menu_admin_station_${station.name}',
                  child: Text(switch (station) {
                    .bar => strings.bar,
                    .kitchen => strings.kitchen,
                  }),
                ),
            ],
            onChanged: (station) => setState(() => _station = station),
          ),
        ),
        Column(
          crossAxisAlignment: .start,
          spacing: 4,
          children: [
            Semantics(
              header: true,
              child: Text(serving.title, style: context.texts.name),
            ),
            Text(_hours.isEmpty ? serving.always : serving.hint),
          ],
        ),
        for (final (index, editor) in _hours.indexed)
          Column(
            key: ObjectKey(editor),
            crossAxisAlignment: .stretch,
            spacing: 8,
            children: [
              if (index > 0) const RealmDivider(space: 8),
              HoursFields(editor: editor, prefix: 'hours_${index}_'),
              _button(
                'hours_${index}_remove_button',
                text: serving.remove,
                icon: RealmIcons.delete,
                onPressed: () => setState(() {
                  _hours.remove(editor);
                  _removed.add(editor);
                }),
              ),
            ],
          ),
        if (_hours.length < maxServingHours)
          _button(
            'add_hours_button',
            text: serving.add,
            icon: RealmIcons.add,
            onPressed: () => setState(() => _hours.add(HoursEditor())),
          ),
      ],
      send: _send,
    );
  }

  static Widget _button(
    String id, {
    required String text,
    required IconData icon,
    required VoidCallback onPressed,
  }) => Align(
    alignment: .centerLeft,
    child: Semantics(
      identifier: 'tavern_menu_admin_$id',
      child: RealmButton.quiet(
        key: ValueKey('tavern_menu_admin_$id'),
        icon: Icon(icon),
        onPressed: onPressed,
        child: Text(text),
      ),
    ),
  );
}
