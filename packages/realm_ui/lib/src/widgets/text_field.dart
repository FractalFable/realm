import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/realm_theme.dart';
import 'field.dart';
import 'text_selection.dart';

/// A field to type into. Inside a [Form], [validator] says what is wrong.
class RealmTextField extends StatefulWidget {
  /// Creates a field.
  const RealmTextField({
    super.key,
    this.controller,
    this.focusNode,
    this.label,
    this.hint,
    this.helper,
    this.error,
    this.prefix,
    this.suffix,
    this.enabled = true,
    this.readOnly = false,
    this.autofocus = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.minLines,
    this.maxLines = 1,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = .none,
    this.inputFormatters = const [],
    this.autofillHints,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.style,
    this.isPlain = false,
  });

  /// Holds the text, or `null` if only [onChanged] matters.
  final TextEditingController? controller;

  /// To move the focus here.
  final FocusNode? focusNode;

  /// What to fill in. Without one, put a `Semantics(label: ...)` around.
  final String? label;

  /// An example, while the field is empty.
  final String? hint;

  /// Says more, below the field.
  final String? helper;

  /// What is wrong, if that does not come from [validator].
  final String? error;

  /// In front of the text.
  final Widget? prefix;

  /// Behind the text, such as a unit or a button.
  final Widget? suffix;

  /// Whether people can use the field.
  final bool enabled;

  /// Whether people can only read and copy the text.
  final bool readOnly;

  /// Whether this has the focus at the start.
  final bool autofocus;

  /// Whether the text is hidden, such as a password.
  final bool obscureText;

  /// Whether the device may correct the text.
  final bool autocorrect;

  /// Whether the device may suggest words.
  final bool enableSuggestions;

  /// How many lines there are at least.
  final int? minLines;

  /// How many lines there are at most, or `null` for any number.
  final int? maxLines;

  /// How many letters fit, or `null` for any number.
  final int? maxLength;

  /// Which keyboard a phone shows.
  final TextInputType? keyboardType;

  /// What the button for "done" on the keyboard does.
  final TextInputAction? textInputAction;

  /// When a phone starts with a capital letter.
  final TextCapitalization textCapitalization;

  /// Change or refuse what people type.
  final List<TextInputFormatter> inputFormatters;

  /// What a password manager may fill in.
  final Iterable<String>? autofillHints;

  /// Returns what is wrong with the text, or `null` if it is good.
  final FormFieldValidator<String>? validator;

  /// Gets the text after every change.
  final ValueChanged<String>? onChanged;

  /// Gets the text when people press Enter.
  final ValueChanged<String>? onSubmitted;

  /// How the text looks, if not as in a form.
  final TextStyle? style;

  /// Whether there is no frame, as for the text of a page that people write.
  /// Then only screen readers get the [label], and nothing shows an error.
  final bool isPlain;

  @override
  State<RealmTextField> createState() => _RealmTextFieldState();
}

class _RealmTextFieldState extends State<RealmTextField>
    implements TextSelectionGestureDetectorBuilderDelegate {
  final _formKey = GlobalKey<FormFieldState<String>>();
  late final _gestures = TextSelectionGestureDetectorBuilder(delegate: this);
  TextEditingController? _ownController;
  FocusNode? _ownFocus;
  late FocusNode _watchedFocus;
  late TextEditingController _watchedController;
  bool _showsHandles = false;

  /// What was in the field at the start, for when the form is reset.
  late String _firstText;

  /// Whether the field was empty when it was last built.
  bool _wasEmpty = true;

  TextEditingController get _controller =>
      widget.controller ?? (_ownController ??= TextEditingController());

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  final editableTextKey = GlobalKey<EditableTextState>();

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => widget.enabled;

  @override
  void initState() {
    super.initState();
    _watch();
    _firstText = _controller.text;
  }

  void _watch() {
    _watchedFocus = _focus
      ..canRequestFocus = widget.enabled
      ..addListener(_rebuild);
    _watchedController = _controller..addListener(_textChanged);
  }

  void _unwatch() {
    _watchedFocus.removeListener(_rebuild);
    _watchedController.removeListener(_textChanged);
  }

  @override
  void didUpdateWidget(RealmTextField old) {
    super.didUpdateWidget(old);
    if (_watchedController != _controller) {
      _firstText = _controller.text;
    }
    if (_watchedFocus != _focus || _watchedController != _controller) {
      _unwatch();
      _watch();
    }
    _focus.canRequestFocus = widget.enabled;
  }

  @override
  void dispose() {
    _unwatch();
    _ownController?.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _rebuild() => setState(() {});

  void _textChanged() {
    final form = _formKey.currentState;
    if (form != null && form.value != _controller.text) {
      form.didChange(_controller.text);
    } else if (_wasEmpty != _controller.text.isEmpty) {
      _rebuild();
    }
  }

  void _reset() {
    if (_controller.text != _firstText) {
      _controller.text = _firstText;
      widget.onChanged?.call(_firstText);
    }
  }

  /// Also brings back a keyboard that was sent away.
  void _type() => editableTextKey.currentState?.requestKeyboard();

  void _selectionChanged(TextSelection _, SelectionChangedCause? cause) {
    // Only fingers need them.
    final showsHandles =
        _gestures.shouldShowSelectionToolbar && cause != .keyboard;
    if (_showsHandles != showsHandles) {
      setState(() => _showsHandles = showsHandles);
    }
  }

  @override
  Widget build(BuildContext context) {
    _wasEmpty = _controller.text.isEmpty;
    return FormField<String>(
      key: _formKey,
      initialValue: _firstText,
      onReset: _reset,
      enabled: widget.enabled,
      validator: widget.validator == null
          ? null
          : (_) => widget.validator!(_controller.text),
      // What is next to the text belongs to it, so a click there does not take the
      // focus away.
      builder: (form) => TextFieldTapRegion(
        child: MouseRegion(
          cursor: widget.enabled ? SystemMouseCursors.text : MouseCursor.defer,
          child: GestureDetector(
            // Next to the text, but still in the frame.
            behavior: .translucent,
            excludeFromSemantics: true,
            onTap: widget.enabled ? _type : null,
            child: widget.isPlain
                ? _name(
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        heightFactor: 1,
                        child: _text(context),
                      ),
                    ),
                  )
                : FieldFrame(
                    label: widget.label,
                    helper: widget.helper,
                    error: widget.error ?? form.errorText,
                    prefix: widget.prefix,
                    suffix: widget.suffix,
                    isFocused: _focus.hasFocus,
                    isEnabled: widget.enabled,
                    wrapBox: _name,
                    child: _text(context),
                  ),
          ),
        ),
      ),
    );
  }

  /// What screen readers say. The whole box is the field for them.
  Widget _name(Widget box) => Semantics(
    container: true,
    enabled: widget.enabled,
    label: widget.label,
    hint: _controller.text.isEmpty ? widget.hint : null,
    maxValueLength: widget.maxLength,
    currentValueLength: widget.maxLength == null
        ? null
        : _controller.text.characters.length,
    onTap: widget.enabled && !widget.readOnly ? _type : null,
    onFocus: widget.enabled ? _focus.requestFocus : null,
    child: box,
  );

  Widget _text(BuildContext context) {
    final RealmStyle(:colors, :texts, :brightness) = RealmStyle.of(context);
    final style = (widget.style ?? texts.body).copyWith(
      color: widget.enabled ? null : colors.inkSoft,
    );
    final isMultiline = widget.maxLines != 1;
    return Stack(
      children: [
        if (widget.hint case final hint? when _controller.text.isEmpty)
          ExcludeSemantics(
            child: Text(
              hint,
              maxLines: isMultiline ? null : 1,
              overflow: .ellipsis,
              style: style.copyWith(color: colors.inkSoft),
            ),
          ),
        _gestures.buildGestureDetector(
          behavior: .translucent,
          child: IgnorePointer(
            ignoring: !widget.enabled,
            child: RepaintBoundary(
              child: EditableText(
                key: editableTextKey,
                controller: _controller,
                focusNode: _focus,
                readOnly: widget.readOnly || !widget.enabled,
                autofocus: widget.autofocus,
                obscureText: widget.obscureText,
                autocorrect: widget.autocorrect,
                enableSuggestions: widget.enableSuggestions,
                minLines: widget.minLines,
                maxLines: widget.maxLines,
                style: style,
                cursorColor: colors.brand,
                backgroundCursorColor: colors.line,
                cursorRadius: const .circular(1),
                selectionColor: colors.brand.withValues(alpha: 0.3),
                selectionControls: leafSelectionControls,
                showSelectionHandles: _showsHandles,
                contextMenuBuilder: buildLeafTextMenu,
                rendererIgnoresPointer: true,
                keyboardAppearance: brightness,
                keyboardType:
                    widget.keyboardType ?? (isMultiline ? .multiline : .text),
                textInputAction: widget.textInputAction,
                textCapitalization: widget.textCapitalization,
                inputFormatters: [
                  ...widget.inputFormatters,
                  if (widget.maxLength case final length?)
                    LengthLimitingTextInputFormatter(length),
                ],
                autofillHints: widget.autofillHints,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                onSelectionChanged: _selectionChanged,
                onSelectionHandleTapped: () =>
                    editableTextKey.currentState?.toggleToolbar(),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
