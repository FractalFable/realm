import 'package:flutter/widgets.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';

/// A text of a note that the person can change where it stands.
///
/// It follows the note when another device or a conflict changes that, but not
/// while it only differs in what [normalize] takes away.
class NoteTextField extends StatefulWidget {
  /// Creates a field for [text].
  const NoteTextField({
    required this.name,
    required this.label,
    required this.text,
    required this.onChanged,
    super.key,
    this.style,
    this.hint,
    this.isMultiline = true,
    this.takesFocus = false,
    this.normalize = _keep,
  });

  /// The key and the identifier of the field.
  final String name;

  /// What screen readers call it.
  final String label;

  /// What the note has.
  final String text;

  /// Gets every change.
  final ValueChanged<String> onChanged;

  /// How it looks.
  final TextStyle? style;

  /// Shown while it is empty.
  final String? hint;

  /// Whether it can have several lines.
  final bool isMultiline;

  /// Whether the person can type at once.
  final bool takesFocus;

  /// What the note makes of the text.
  final String Function(String text) normalize;

  static String _keep(String text) => text;

  @override
  State<NoteTextField> createState() => _NoteTextFieldState();
}

class _NoteTextFieldState extends State<NoteTextField> {
  late final _controller = TextEditingController(text: widget.text);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.takesFocus) {
      _focus.requestFocus();
    }
  }

  @override
  void didUpdateWidget(NoteTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.normalize(_controller.text) != widget.text) {
      _controller.text = widget.text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    identifier: widget.name,
    child: RealmTextField(
      key: ValueKey(widget.name),
      isPlain: true,
      controller: _controller,
      focusNode: _focus,
      label: widget.label,
      hint: widget.hint,
      style: widget.style,
      maxLines: widget.isMultiline ? null : 1,
      textCapitalization: .sentences,
      onChanged: widget.onChanged,
    ),
  );
}

/// The title of a note.
class NoteTitleField extends StatelessWidget {
  /// Creates a field for the title of [note].
  const NoteTitleField({
    required this.note,
    required this.onChanged,
    super.key,
  });

  /// Whose title it is.
  final NoteDocument note;

  /// Gets every change.
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => NoteTextField(
    // The next note starts with its own title.
    key: ValueKey(note.id),
    name: 'grimoire_active_note_title',
    label: 'Title',
    text: note.title,
    hint: GrimoireWorkspaceCubit.untitled,
    style: context.texts.heading,
    isMultiline: false,
    normalize: (text) => switch (text.trim()) {
      '' => GrimoireWorkspaceCubit.untitled,
      final title => title,
    },
    onChanged: onChanged,
  );
}

/// A paragraph, heading, quote, code, or task of a note.
class TextBlockEditor extends StatelessWidget {
  /// Creates an editor for [block].
  const TextBlockEditor({
    required this.block,
    required this.takesFocus,
    required this.onChanged,
    required this.onDelete,
    super.key,
  });

  /// What to edit.
  final RichTextBlock block;

  /// Whether the person can type at once.
  final bool takesFocus;

  /// Gets the changed block.
  final ValueChanged<RichTextBlock> onChanged;

  /// Takes the block away.
  final VoidCallback onDelete;

  RichTextBlock _with({String? text, RichTextStyle? style, bool? checked}) {
    final newStyle = style ?? block.style;
    return RichTextBlock(
      id: block.id,
      text: text ?? block.text,
      style: newStyle,
      checked: newStyle == .checklist
          ? checked ?? block.checked ?? false
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    final isTask = block.style == .checklist;
    final isDone = block.checked ?? false;
    return Row(
      crossAxisAlignment: .start,
      children: [
        if (isTask)
          Semantics(
            identifier: 'grimoire_checklist_${block.id}',
            checked: isDone,
            child: RealmIconButton(
              key: ValueKey('grimoire_checklist_${block.id}'),
              tooltip: isDone ? 'Done' : 'Not done yet',
              icon: Icon(isDone ? RealmIcons.checkSquare : RealmIcons.square),
              onPressed: () => onChanged(_with(checked: !isDone)),
            ),
          ),
        Expanded(
          child: NoteTextField(
            name: 'grimoire_text_${block.id}',
            label: _names[block.style]!,
            text: block.text,
            hint: isTask ? 'What to do' : 'Write here',
            takesFocus: takesFocus,
            style: switch (block.style) {
              .heading1 => texts.title,
              .heading2 => texts.heading,
              .heading3 => texts.name,
              .quote => texts.body.copyWith(fontStyle: .italic),
              .code => texts.body.copyWith(fontFamily: 'monospace'),
              .checklist when isDone => texts.body.copyWith(
                decoration: .lineThrough,
              ),
              .paragraph || .checklist => texts.body,
            },
            onChanged: (text) => onChanged(_with(text: text)),
          ),
        ),
        Semantics(
          identifier: 'grimoire_text_menu_${block.id}',
          child: RealmMenuButton<RichTextStyle?>(
            key: ValueKey('grimoire_text_menu_${block.id}'),
            tooltip: 'Change this part',
            selected: block.style,
            options: [
              for (final MapEntry(key: style, value: name) in _names.entries)
                RealmOption(
                  value: style,
                  identifier: 'grimoire_text_style_${style.name}',
                  key: ValueKey('grimoire_text_style_${style.name}'),
                  child: Text(name),
                ),
              const RealmOption(
                value: null,
                identifier: 'grimoire_text_delete',
                key: ValueKey('grimoire_text_delete'),
                icon: Icon(RealmIcons.delete),
                child: Text('Delete this part'),
              ),
            ],
            onSelected: (style) =>
                style == null ? onDelete() : onChanged(_with(style: style)),
          ),
        ),
      ],
    );
  }

  static const _names = {
    RichTextStyle.paragraph: 'Text',
    RichTextStyle.heading1: 'Large heading',
    RichTextStyle.heading2: 'Heading',
    RichTextStyle.heading3: 'Small heading',
    RichTextStyle.checklist: 'Task',
    RichTextStyle.quote: 'Quote',
    RichTextStyle.code: 'Code',
  };
}
