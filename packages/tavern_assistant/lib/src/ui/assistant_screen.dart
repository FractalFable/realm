import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/assistant_cubit.dart';
import '../cubit/conversation.dart';
import 'assistant_strings.dart';
import 'change_card.dart';

/// A conversation with the assistant.
///
/// Needs an [AssistantCubit] above it.
class AssistantScreen extends StatefulWidget {
  /// Creates the screen for an admin, or for someone else.
  const AssistantScreen({required this.isAdmin, super.key});

  /// Whether the assistant knows what was sold. The server decides that.
  final bool isAdmin;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _question = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _question.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _ask(String text) {
    final cubit = context.read<AssistantCubit>();
    if (cubit.state.isWaiting || normalizeAssistantQuestion(text) == null) {
      return; // Better keep what was typed.
    }
    _question.clear();
    unawaited(cubit.ask(text));
  }

  /// Not `LengthLimitingTextInputFormatter`, because the limit is in the places
  /// that characters take, and an emoji takes several.
  static TextEditingValue _cut(TextEditingValue typed) {
    if (typed.text.length <= maxAssistantQuestionLength) {
      return typed;
    }
    final text = StringBuffer();
    for (final character in typed.text.characters) {
      if (text.length + character.length > maxAssistantQuestionLength) {
        break;
      }
      text.write(character);
    }
    return TextEditingValue(
      text: '$text',
      selection: .collapsed(offset: text.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AssistantStrings.of(context);
    final cubit = context.watch<AssistantCubit>();
    final AssistantState(:exchanges) = cubit.state;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                ),
                if (exchanges.isNotEmpty)
                  assistantControl(
                    'start_again_button',
                    (key) => IconButton(
                      key: key,
                      tooltip: strings.startAgain,
                      icon: const Icon(Icons.add_comment_outlined),
                      onPressed: cubit.canStartAgain ? cubit.startAgain : null,
                    ),
                  ),
              ],
            ),
            Expanded(
              child: exchanges.isEmpty
                  ? _intro(strings)
                  : _conversation(strings, cubit),
            ),
            _input(strings, cubit),
            Text(
              strings.warning,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: .center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _intro(AssistantStrings strings) => ListView(
    children: [
      Text(strings.intro),
      const SizedBox(height: 12),
      Text(strings.privacy),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (index, example) in [
            ...strings.examples,
            if (widget.isAdmin) strings.adminExample,
          ].indexed)
            assistantControl(
              'example_$index',
              (key) => ActionChip(
                key: key,
                materialTapTargetSize: .padded,
                label: Text(example),
                onPressed: () => _ask(example),
              ),
            ),
        ],
      ),
    ],
  );

  Widget _conversation(AssistantStrings strings, AssistantCubit cubit) {
    final AssistantState(:exchanges, :error, :isWaiting) = cubit.state;
    // In reverse, so that it stays at the newest.
    return ListView(
      reverse: true,
      children: [
        if (isWaiting)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
              alignment: .centerLeft,
              child: CircularProgressIndicator(semanticsLabel: strings.waiting),
            ),
          ),
        if (error != null) _error(strings, strings.explain(error), cubit),
        for (final (index, exchange) in exchanges.indexed.toList().reversed)
          _exchange(strings, cubit, index, exchange),
      ],
    );
  }

  Widget _error(AssistantStrings strings, String text, AssistantCubit cubit) =>
      Column(
        crossAxisAlignment: .start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              text,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          assistantControl(
            'retry_button',
            (key) => TextButton(
              key: key,
              onPressed: cubit.retry,
              child: Text(strings.retry),
            ),
          ),
        ],
      );

  Widget _exchange(
    AssistantStrings strings,
    AssistantCubit cubit,
    int index,
    Exchange exchange,
  ) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        _bubble(
          exchange.question,
          label: '${strings.you}: ${exchange.question}',
          alignment: .centerRight,
          color: colors.primaryContainer,
          textColor: colors.onPrimaryContainer,
        ),
        if (exchange.answer case final answer? when answer.isNotEmpty)
          _bubble(
            answer,
            label: '${strings.title}: $answer',
            alignment: .centerLeft,
            color: colors.surfaceContainerHighest,
            textColor: colors.onSurface,
            isNew: index == cubit.state.exchanges.length - 1,
          ),
        for (final (change, suggested) in exchange.changes.indexed)
          ChangeCard(
            id: '${index}_$change',
            change: suggested,
            onConfirm: () => cubit.confirm(index, change),
            onDismiss: () => cubit.dismiss(index, change),
          ),
      ],
    );
  }

  Widget _bubble(
    String text, {
    required String label,
    required Alignment alignment,
    required Color color,
    required Color textColor,
    bool isNew = false,
  }) => Align(
    alignment: alignment,
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      constraints: const BoxConstraints(maxWidth: 560),
      decoration: BoxDecoration(color: color, borderRadius: .circular(16)),
      child: Semantics(
        liveRegion: isNew,
        child: Text(
          text,
          semanticsLabel: label,
          style: TextStyle(color: textColor),
        ),
      ),
    ),
  );

  Widget _input(AssistantStrings strings, AssistantCubit cubit) => Row(
    crossAxisAlignment: .end,
    spacing: 8,
    children: [
      Expanded(
        child: assistantControl(
          'question_field',
          (key) => TextField(
            key: key,
            controller: _question,
            focusNode: _focus,
            minLines: 1,
            maxLines: 4,
            textInputAction: .send,
            textCapitalization: .sentences,
            inputFormatters: [
              TextInputFormatter.withFunction((_, typed) => _cut(typed)),
            ],
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: strings.field,
            ),
            onSubmitted: (text) {
              _ask(text);
              _focus.requestFocus();
            },
          ),
        ),
      ),
      assistantControl(
        'send_button',
        (key) => IconButton.filled(
          key: key,
          tooltip: strings.send,
          icon: const Icon(Icons.send_outlined),
          onPressed: cubit.state.isWaiting ? null : () => _ask(_question.text),
        ),
      ),
    ],
  );
}
