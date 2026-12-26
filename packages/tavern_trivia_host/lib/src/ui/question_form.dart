import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_texts/tavern_texts.dart';

import '../cubit/trivia_questions_cubit.dart';
import 'trivia_host_controls.dart';
import 'trivia_host_strings.dart';

/// Opens the form for [question], or for a new one.
///
/// Needs a [TriviaQuestionsCubit] above [context].
Future<void> editQuestion(BuildContext context, {TriviaQuestionDto? question}) {
  final cubit = context.read<TriviaQuestionsCubit>();
  final languages = languagesOf([
    if (cubit.state case TriviaQuestionsReady(:final all))
      for (final question in all.questions) question.text,
  ]);
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is typed.
    builder: (_) => _QuestionForm(
      question: question,
      languages: languages,
      send: cubit.save,
    ),
  );
}

/// It stays open until the server has saved the question, so that a lost
/// connection loses nobody's typing, or until the server no longer accepts the
/// person, because the app then takes them elsewhere.
class _QuestionForm extends StatefulWidget {
  const _QuestionForm({
    required this.question,
    required this.languages,
    required this.send,
  });

  final TriviaQuestionDto? question;
  final Set<GuestLanguage> languages;
  final Future<ApiResult<void>> Function(SaveTriviaQuestionRequest request)
  send;

  @override
  State<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<_QuestionForm> {
  final _formKey = GlobalKey<FormState>();
  late final _languages = {...widget.languages};
  late final _text = TextEditors(widget.question?.text);
  late final _answers = [
    for (var i = 0; i < maxTriviaAnswers; i++)
      TextEditors(widget.question?.answers.elementAtOrNull(i)),
  ];
  late int? _correct = widget.question?.correct;
  bool _isBusy = false;
  ApiError? _error;

  @override
  void dispose() {
    for (final editors in [_text, ..._answers]) {
      editors.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    // Without the empty ones, the right one can move up.
    final answers = _answers.where((answer) => !answer.isBlank).toList();
    // The question and its answers have to be in the same languages. So one that
    // no field shows can stay only until there is an answer without it.
    final others = answers.fold(
      _text.otherLanguages,
      (others, answer) => others.intersection(answer.otherLanguages),
    );
    final result = await widget.send(
      .new(
        id: widget.question?.id,
        text: _text.valueWith(others)!,
        answers: [for (final answer in answers) answer.valueWith(others)!],
        correct: answers.indexOf(_answers[_correct!]),
      ),
    );
    if (!mounted) {
      return;
    }
    if (result.isOk || isRefusal(result.errorOrNull)) {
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

  String? _checkText(TriviaHostStrings strings, String text) {
    if (_text.isBlank) {
      return strings.oneQuestion;
    }
    return text.isEmpty
        ? null
        : _checkLine(strings, text, maxTriviaQuestionLength);
  }

  String? _checkAnswer(
    TriviaHostStrings strings,
    int index,
    GuestLanguage language,
  ) {
    final text = _answers[index].typed(language);
    final hasQuestion = _text.typed(language).isNotEmpty;
    if (text.isEmpty) {
      final isNeeded = index < minTriviaAnswers || !_answers[index].isBlank;
      return hasQuestion && isNeeded ? strings.missingAnswer : null;
    }
    if (!hasQuestion) {
      return strings.missingQuestion;
    }
    if (_checkLine(strings, text, maxTriviaAnswerLength) case final problem?) {
      return problem;
    }
    final isRepeated = _answers
        .take(index)
        .any((a) => a.typed(language).toLowerCase() == text.toLowerCase());
    return isRepeated ? strings.sameAnswer : null;
  }

  /// The rule of the server for a text that is not empty.
  static String? _checkLine(
    TriviaHostStrings strings,
    String text,
    int maxLength,
  ) => text.runes.length > maxLength
      ? strings.tooLong(maxLength)
      : isTriviaQuestion(LocalizedText({'en': text}))
      ? null
      : strings.unusableText;

  @override
  Widget build(BuildContext context) {
    final strings = TriviaHostStrings.of(context);
    return PopScope(
      canPop: !_isBusy,
      child: AlertDialog(
        key: const ValueKey('tavern_trivia_host_question_dialog'),
        scrollable: true,
        title: Text(
          widget.question == null ? strings.addQuestion : strings.editQuestion,
        ),
        content: SizedBox(
          width: 560,
          child: Form(
            key: _formKey,
            // The first keeps the keyboard out, and the second one taps.
            child: ExcludeFocus(
              excluding: _isBusy,
              child: AbsorbPointer(absorbing: _isBusy, child: _fields(strings)),
            ),
          ),
        ),
        actions: [
          triviaControl(
            'cancel_button',
            (key) => TextButton(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(strings.cancel),
            ),
          ),
          triviaControl(
            'save_button',
            (key) => FilledButton(
              key: key,
              onPressed: _isBusy ? null : _save,
              child: Text(_isBusy ? strings.loading : strings.save),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fields(TriviaHostStrings strings) => Column(
    crossAxisAlignment: .stretch,
    spacing: 16,
    children: [
      Text(strings.sameLanguages),
      for (final language in GuestLanguage.values.where(_languages.contains))
        _field(
          'question_${language.name}',
          strings.question(language),
          _text.byLanguage[language]!,
          maxLines: 4,
          validator: (text) => _checkText(strings, text),
        ),
      MoreLanguages(
        prefix: 'tavern_trivia_host',
        shown: _languages,
        onAdd: (language) => setState(() => _languages.add(language)),
      ),
      FormField<int>(
        initialValue: _correct,
        validator: (index) => index == null || _answers[index].isBlank
            ? strings.markCorrect
            : null,
        builder: (field) => RadioGroup<int>(
          groupValue: field.value,
          onChanged: (index) {
            _correct = index;
            field.didChange(index);
          },
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 16,
            children: [
              if (field.errorText == null)
                Text(strings.markCorrect)
              else
                _errorText('correct_error', strings.markCorrect),
              for (var i = 0; i < maxTriviaAnswers; i++) _answer(strings, i),
            ],
          ),
        ),
      ),
      if (_error case final error?)
        _errorText('error', strings.explain(error, conflict: strings.full)),
    ],
  );

  Widget _answer(TriviaHostStrings strings, int index) => Row(
    spacing: 8,
    children: [
      MergeSemantics(
        child: Semantics(
          label: strings.isCorrect(index + 1),
          child: triviaControl(
            'correct_$index',
            (key) => Radio<int>(key: key, value: index),
          ),
        ),
      ),
      Expanded(
        child: Column(
          spacing: 8,
          children: [
            for (final language in GuestLanguage.values.where(
              _languages.contains,
            ))
              _field(
                'answer_${index}_${language.name}',
                strings.answer(index + 1, language),
                _answers[index].byLanguage[language]!,
                validator: (_) => _checkAnswer(strings, index, language),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _field(
    String id,
    String label,
    TextEditingController controller, {
    required String? Function(String text) validator,
    int maxLines = 1,
  }) => triviaControl(
    '${id}_field',
    (key) => TextFormField(
      key: key,
      controller: controller,
      minLines: 1,
      maxLines: maxLines,
      // A question is one line, though it can wrap, also when it is pasted.
      keyboardType: .text,
      inputFormatters: [
        FilteringTextInputFormatter.deny(
          RegExp(r'\s+'),
          replacementString: ' ',
        ),
      ],
      textCapitalization: .sentences,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        errorMaxLines: 3,
      ),
      validator: (text) => validator((text ?? '').trim()),
    ),
  );

  Widget _errorText(String id, String text) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      key: ValueKey('tavern_trivia_host_$id'),
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
