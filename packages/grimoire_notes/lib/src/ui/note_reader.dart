import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:grimoire_core/grimoire_core.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';

/// What a note says, without a way to change it, such as in the trash.
///
/// Needs a [GrimoireWorkspaceCubit] above it, for the titles of linked notes.
class NoteReader extends StatelessWidget {
  /// Creates a view of the parts of [note]. Its title is not among them.
  const NoteReader({required this.note, super.key});

  /// What to show.
  final NoteDocument note;

  @override
  Widget build(BuildContext context) {
    final titlesById = switch (context.watch<GrimoireWorkspaceCubit>().state) {
      GrimoireWorkspaceReady(:final notes, :final trash) => {
        for (final other in [...notes, ...trash]) other.id: other.title,
      },
      _ => const <String, String>{},
    };
    final blocks = [
      for (final block in note.blocks)
        if (block is! RichTextBlock || block.text.trim().isNotEmpty)
          _block(context, block, titlesById),
    ];
    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      spacing: 10,
      children: [
        if (blocks.isEmpty)
          Text('This note is empty.', style: context.texts.small)
        else
          ...blocks,
        if (note.tags.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in note.tags) RealmTag(child: Text('#$tag')),
            ],
          ),
      ],
    );
  }

  static Widget _block(
    BuildContext context,
    NoteBlock block,
    Map<String, String> titlesById,
  ) {
    final texts = context.texts;
    return switch (block) {
      RichTextBlock(:final text, :final style, :final checked) =>
        switch (style) {
          .heading1 => Text(text, style: texts.title),
          .heading2 => Text(text, style: texts.heading),
          .heading3 => Text(text, style: texts.name),
          .quote => Text(text, style: texts.body.copyWith(fontStyle: .italic)),
          .code => Text(
            text,
            style: texts.body.copyWith(fontFamily: 'monospace'),
          ),
          .checklist => Semantics(
            checked: checked ?? false,
            child: _WithIcon(
              checked ?? false ? RealmIcons.checkSquare : RealmIcons.square,
              text,
            ),
          ),
          .paragraph => Text(text),
        },
      NoteLinkBlock(:final alias, :final targetNoteId) => _WithIcon(
        RealmIcons.arrowUpRight,
        alias ?? titlesById[targetNoteId] ?? 'Missing note',
      ),
      WebEmbedBlock(:final title, :final url) => _WithIcon(
        RealmIcons.globe,
        title == null ? '$url' : '$title ($url)',
      ),
      ScriptBlock(:final source) => Text(
        source,
        style: texts.body.copyWith(fontFamily: 'monospace'),
      ),
      A2uiBlock(:final prompt) => _WithIcon(
        RealmIcons.info,
        prompt ?? 'Interactive part',
      ),
    };
  }
}

class _WithIcon extends StatelessWidget {
  const _WithIcon(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: .start,
    spacing: 8,
    children: [
      Icon(icon, size: 20),
      Expanded(child: Text(text)),
    ],
  );
}
