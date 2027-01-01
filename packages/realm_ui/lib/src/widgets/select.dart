import 'package:flutter/widgets.dart';

import '../icons/realm_icons.dart';
import '../theme/realm_theme.dart';
import 'field.dart';
import 'menu.dart';
import 'pressable.dart';

/// A field to pick one of [options] from a menu. Inside a [Form], [validator]
/// says what is wrong. A reset of the form calls [onChanged] with the first
/// choice again; where that was none, [T] must be able to be `null`.
class RealmSelect<T> extends StatefulWidget {
  /// Creates a field.
  const RealmSelect({
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
    this.label,
    this.hint,
    this.helper,
    this.error,
    this.validator,
    this.choose,
  });

  /// What is chosen, or `null` for nothing yet. The field shows a new choice
  /// once it is built again with it.
  final T? value;

  /// What people can choose.
  final List<RealmOption<T>> options;

  /// Gets the new choice. It is `null` while there is none.
  // ignore: unsafe_variance, as in every control that has a choice
  final ValueChanged<T>? onChanged;

  /// What to choose.
  final String? label;

  /// Is there while nothing is chosen.
  final String? hint;

  /// Says more, below the field.
  final String? helper;

  /// What is wrong, if that does not come from [validator].
  final String? error;

  /// Returns what is wrong with the choice, or `null` if it is good.
  // ignore: unsafe_variance, as in every control that has a choice
  final FormFieldValidator<T>? validator;

  /// Lets people choose in another way than from a menu, such as in a dialog
  /// with a search. Returns `null` if they pick nothing. [options] then only say
  /// how the field shows [value].
  final Future<T?> Function()? choose;

  @override
  State<RealmSelect<T>> createState() => _RealmSelectState<T>();
}

class _RealmSelectState<T> extends State<RealmSelect<T>> {
  final _formKey = GlobalKey<FormFieldState<T>>();
  late final T? _first;

  @override
  void initState() {
    super.initState();
    _first = widget.value;
  }

  void _reset() {
    if (_first case final T first when first != widget.value) {
      widget.onChanged?.call(first);
    }
  }

  @override
  void didUpdateWidget(RealmSelect<T> old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      // Not while everything is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final form = _formKey.currentState;
        if (mounted && form != null && form.value != widget.value) {
          form.didChange(widget.value);
        }
      });
    }
  }

  Future<void> _open(BuildContext context) async {
    if (widget.choose case final choose?) {
      final choice = await choose();
      if (choice != null && mounted) _take(choice);
      return;
    }
    final choice = await showRealmMenu(
      context: context,
      options: widget.options,
      selected: widget.value,
      fillsWidth: true,
    );
    if (choice != null && mounted) _take(choice.value);
  }

  void _take(T choice) {
    _formKey.currentState?.didChange(choice);
    widget.onChanged?.call(choice);
  }

  @override
  Widget build(BuildContext context) => FormField<T>(
    key: _formKey,
    initialValue: _first,
    onReset: _reset,
    enabled: widget.onChanged != null,
    validator: widget.validator == null
        ? null
        : (_) => widget.validator!(widget.value),
    builder: (form) {
      final isEnabled = widget.onChanged != null;
      final chosen = widget.options
          .where((option) => option.value == widget.value)
          .firstOrNull;
      return RealmPressable.builder(
        onPressed: isEnabled ? () => _open(form.context).ignore() : null,
        builder: (context, states) => PressTint(
          states: states.difference({WidgetState.focused}),
          part: .control,
          child: Semantics(
            label: widget.label,
            child: FieldFrame(
              label: widget.label,
              helper: widget.helper,
              error: widget.error ?? form.errorText,
              isFocused: states.contains(WidgetState.focused),
              isEnabled: isEnabled,
              suffix: const Icon(RealmIcons.chevronDown),
              child: DefaultTextStyle(
                style: context.texts.body.copyWith(
                  color: isEnabled && chosen != null
                      ? null
                      : context.colors.inkSoft,
                ),
                maxLines: 2,
                overflow: .ellipsis,
                // As high as a line of text, also while nothing is chosen.
                child: chosen?.child ?? Text(widget.hint ?? ' '),
              ),
            ),
          ),
        ),
      );
    },
  );
}
