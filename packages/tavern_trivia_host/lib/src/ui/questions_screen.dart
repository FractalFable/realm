import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/trivia_questions_cubit.dart';
import 'question_form.dart';
import 'trivia_host_controls.dart';
import 'trivia_host_strings.dart';

/// The questions that a quiz can ask, for admins.
///
/// Needs a [TriviaQuestionsCubit] above it.
class QuestionsScreen extends StatefulWidget {
  /// Creates the screen.
  const QuestionsScreen({required this.onClose, super.key});

  /// Goes back to the quiz.
  final VoidCallback onClose;

  @override
  State<QuestionsScreen> createState() => _QuestionsScreenState();
}

class _QuestionsScreenState extends State<QuestionsScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _isFound(TriviaQuestionDto question, String words) =>
      [question.text, ...question.answers].any(
        (text) => text.translations.values.any(
          (value) => value.toLowerCase().contains(words),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final strings = TriviaHostStrings.of(context);
    final cubit = context.watch<TriviaQuestionsCubit>();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Row(
              children: [
                triviaControl(
                  'back_button',
                  (key) => IconButton(
                    key: key,
                    tooltip: strings.back,
                    icon: const Icon(Icons.arrow_back),
                    onPressed: widget.onClose,
                  ),
                ),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings.questions,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: switch (cubit.state) {
                TriviaQuestionsLoading() => const TriviaLoading(),
                TriviaQuestionsFailure(:final error) => TriviaFailure(
                  text: strings.explain(error, conflict: strings.full),
                  onRetry: cubit.load,
                ),
                TriviaQuestionsReady(:final all) => _list(
                  context,
                  strings,
                  all.questions,
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    TriviaHostStrings strings,
    List<TriviaQuestionDto> all,
  ) {
    final words = _search.text.trim().toLowerCase();
    final found = [
      for (final question in all)
        if (_isFound(question, words)) question,
    ];
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            spacing: 16,
            children: [
              Expanded(
                child: triviaControl(
                  'search_field',
                  (key) => TextField(
                    key: key,
                    controller: _search,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.search),
                      labelText: '${strings.search} (${all.length})',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ),
              triviaControl(
                'add_button',
                (key) => IconButton.filled(
                  key: key,
                  tooltip: strings.addQuestion,
                  icon: const Icon(Icons.add),
                  onPressed: () => editQuestion(context),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: found.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    all.isEmpty ? strings.noQuestions : strings.nothingFound,
                    textAlign: .center,
                  ),
                )
              : ListView.builder(
                  itemCount: found.length,
                  itemBuilder: (context, index) => _QuestionRow(
                    key: ValueKey('question ${found[index].id}'),
                    question: found[index],
                  ),
                ),
        ),
      ],
    );
  }
}

class _QuestionRow extends StatefulWidget {
  const _QuestionRow({required this.question, super.key});

  final TriviaQuestionDto question;

  @override
  State<_QuestionRow> createState() => _QuestionRowState();
}

class _QuestionRowState extends State<_QuestionRow> {
  bool _isGoing = false;

  @override
  Widget build(BuildContext context) {
    final strings = TriviaHostStrings.of(context);
    final question = widget.question;
    final text = question.text.resolve(strings.name);
    return Row(
      children: [
        Expanded(
          child: triviaControl(
            'open_${question.id}',
            (key) => ListTile(
              key: key,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text(text),
              subtitle: Text(
                question.answers[question.correct].resolve(strings.name),
              ),
              onTap: _isGoing
                  ? null
                  : () => editQuestion(context, question: question),
            ),
          ),
        ),
        triviaControl(
          'delete_${question.id}',
          (key) => IconButton(
            key: key,
            tooltip: '${strings.delete}: $text',
            icon: const Icon(Icons.delete_outlined),
            onPressed: _isGoing ? null : () => _delete(strings, text),
          ),
        ),
      ],
    );
  }

  Future<void> _delete(TriviaHostStrings strings, String text) async {
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<TriviaQuestionsCubit>();
    final isSure = await confirm(
      context,
      title: '${strings.delete}: $text',
      text: strings.deleteQuestion,
      action: strings.delete,
    );
    if (!isSure || !mounted) {
      return;
    }
    setState(() => _isGoing = true);
    final result = await cubit.delete(widget.question.id);
    if (mounted) {
      setState(() => _isGoing = false);
    }
    // The app checks who is signed in after a refusal, and this list goes.
    if (result.errorOrNull case final error? when !isRefusal(error)) {
      say(messenger, strings.explain(error, conflict: strings.full));
    }
  }
}
