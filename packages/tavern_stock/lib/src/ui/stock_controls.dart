import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/stock_cubit.dart';
import '../repositories/stock_repository.dart';
import 'stock_strings.dart';

/// Gives a control the same name for tests and for the browser.
Widget stockControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_stock_$id',
  child: build(ValueKey('tavern_stock_$id')),
);

/// Whether [result] says that this person may not do this any more. The app
/// itself deals with that.
bool isRefusal(ApiResult<Object?> result) => switch (result.errorOrNull?.code) {
  .unauthorized || .forbidden => true,
  _ => false,
};

/// Makes a change, and says so if it failed.
Future<void> tellIfFailed(
  BuildContext context,
  Future<ApiResult<void>> Function(StockRepository stock) change,
) async {
  final strings = StockStrings.of(context);
  final toasts = RealmToasts.of(context);
  final result = await context.read<StockCubit>().change(change);
  if (result.errorOrNull case final error? when !isRefusal(result)) {
    toasts.show(strings.explain(error));
  }
}

/// Asks the question [title], explained by [text].
Future<bool> confirmStock(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
}) async {
  final strings = StockStrings.of(context);
  final isSure = await showRealmDialog<bool>(
    context: context,
    builder: (context) => RealmDialog(
      key: const ValueKey('tavern_stock_confirm_dialog'),
      title: Text(title),
      content: Text(text),
      actions: [
        stockControl(
          'cancel_button',
          (key) => RealmButton.quiet(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
        ),
        stockControl(
          'confirm_button',
          (key) => RealmButton(
            key: key,
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

/// The number in [text], such as `24`, or `null` if it is not a whole one.
int? parseCount(String text) =>
    _digits.hasMatch(text.trim()) ? int.parse(text.trim()) : null;

final _digits = RegExp(r'^\d{1,9}$');

/// The millilitres in a number of litres, such as `0.5` or `0,5`, or `null` if
/// it is not one.
int? parseLitres(String text) {
  final match = _litres.firstMatch(text.trim());
  return match == null
      ? null
      : int.parse(match[1]!) * 1000 +
            int.parse((match[2] ?? '').padRight(3, '0'));
}

final _litres = RegExp(r'^(\d{1,4})(?:[.,](\d{1,3}))?$');

/// A field for a whole number, or for litres if [isLitres].
class StockNumberField extends StatelessWidget {
  /// Creates the field with this [id].
  const StockNumberField({
    required this.id,
    required this.label,
    required this.controller,
    required this.isValid,
    super.key,
    this.isLitres = false,
    this.isOptional = false,
    this.mistake,
    this.onSubmitted,
  });

  /// Its name for tests and for the browser.
  final String id;

  /// What to enter.
  final String label;

  /// What is typed.
  final TextEditingController controller;

  /// Says whether the number, or the millilitres, can be right.
  final bool Function(int value) isValid;

  /// Whether people type litres. The code always sees millilitres.
  final bool isLitres;

  /// Whether it can stay empty.
  final bool isOptional;

  /// What to say if the number is not valid, instead of an example.
  final String? mistake;

  /// Called for the Enter key.
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final strings = StockStrings.of(context);
    // The label of a field has one line, which cuts it off in large text. Then
    // nobody could tell full kegs from what is left in the open one.
    final isLarge = MediaQuery.textScalerOf(context).scale(16) > 20;
    final field = stockControl(
      id,
      (key) => RealmTextField(
        key: key,
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(decimal: isLitres),
        label: isLarge ? null : label,
        onSubmitted: (_) => onSubmitted?.call(),
        validator: (text) {
          if (isOptional && (text ?? '').trim().isEmpty) {
            return null;
          }
          final value = isLitres
              ? parseLitres(text ?? '')
              : parseCount(text ?? '');
          return value != null && isValid(value)
              ? null
              : mistake ??
                    (isLitres ? strings.invalidLitres : strings.invalidCount);
        },
      ),
    );
    return isLarge
        ? MergeSemantics(
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 4,
              children: [Text(label), field],
            ),
          )
        : field;
  }
}

/// A dialog with a form. It stays open until the server has saved it.
class StockFormDialog extends StatefulWidget {
  /// Creates the dialog around [children].
  const StockFormDialog({
    required this.title,
    required this.send,
    required this.children,
    super.key,
  });

  /// What the form is for.
  final String title;

  /// Sends what is typed, once every field is right.
  final Future<ApiResult<void>> Function() send;

  /// The fields. They get what saves the form, for the Enter key.
  final List<Widget> Function(VoidCallback save) children;

  @override
  State<StockFormDialog> createState() => _StockFormDialogState();
}

class _StockFormDialogState extends State<StockFormDialog> {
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
    if (result.isOk || isRefusal(result)) {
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
    final strings = StockStrings.of(context);
    return PopScope(
      canPop: !_isBusy,
      child: RealmDialog(
        key: const ValueKey('tavern_stock_form_dialog'),
        title: Text(widget.title),
        content: SizedBox(
          width: 400,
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
                    ...widget.children(_save),
                    if (_error case final error?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          strings.explain(error),
                          key: const ValueKey('tavern_stock_error'),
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
          stockControl(
            'cancel_button',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          stockControl(
            'save_button',
            (key) => RealmButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }
}
