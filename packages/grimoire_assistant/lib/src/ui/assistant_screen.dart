import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/assistant_cubit.dart';
import '../repositories/ai_choice.dart';
import '../repositories/readable_notes.dart';
import '../services/note_answerer.dart';
import 'ai_setup_page.dart';
import 'assistant_controls.dart';
import 'readable_notes_page.dart';

/// Opens the questions about [notes] over the whole page.
///
/// [onOpenNote] gets the note that an answer is from, once this has closed.
Future<void> showAssistant(
  BuildContext context, {
  required AssistantCubit cubit,
  required ReadableNotes notes,
  required ValueChanged<String> onOpenNote,
  String? pageOrigin,
  bool isDemo = false,
}) async {
  final noteId = await showRealmPage<String>(
    context: context,
    canDismiss: true,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: AssistantScreen(
        notes: notes,
        pageOrigin: pageOrigin,
        isDemo: isDemo,
      ),
    ),
  );
  if (noteId != null && context.mounted) {
    onOpenNote(noteId);
  }
}

/// Questions about somebody's own notes, and the answers. It closes with the id
/// of a note that the person wants to see.
///
/// Needs an [AssistantCubit] above it.
class AssistantScreen extends StatefulWidget {
  /// Creates the screen.
  const AssistantScreen({
    required this.notes,
    super.key,
    this.pageOrigin,
    this.isDemo = false,
  });

  /// The open notes.
  final ReadableNotes notes;

  /// The address of this page, which a program on this device has to allow.
  final String? pageOrigin;

  /// Whether nothing stays, because nobody has signed in.
  final bool isDemo;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  static const _longestQuestion = 1000;

  final _question = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _question.dispose();
    _focus.dispose();
    super.dispose();
  }

  AssistantCubit get _cubit => context.read<AssistantCubit>();

  void _ask() {
    if (_cubit.ask(_question.text)) {
      _question.clear();
    }
    _focus.requestFocus();
  }

  void _cancel() {
    final question = _cubit.cancel();
    // Not over what the person has typed meanwhile.
    if (question != null && _question.text.trim().isEmpty) {
      _question.text = question;
    }
    _focus.requestFocus();
  }

  void _setUp(AiChoice? current) {
    final cubit = _cubit;
    unawaited(
      showRealmPage<void>(
        context: context,
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: AiSetupPage(
            current: current,
            pageOrigin: widget.pageOrigin,
            isDemo: widget.isDemo,
          ),
        ),
      ),
    );
  }

  void _chooseNotes(AiChoice choice) => unawaited(
    showRealmPage<void>(
      context: context,
      canDismiss: true,
      builder: (_) =>
          ReadableNotesPage(notes: widget.notes, reader: choice.reader),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AssistantCubit>().state;
    return RealmPage(
      topBar: RealmTopBar(
        title: const Text('Ask your notes'),
        backKey: const ValueKey('grimoire_ai_back'),
        actions: [
          if (state case AssistantReady(:final choice, :final exchanges)) ...[
            if (exchanges.isNotEmpty)
              assistantControl(
                'start_again',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: 'Start again',
                  icon: const Icon(RealmIcons.arrowCounterClockwise),
                  onPressed: _cubit.startAgain,
                ),
              ),
            assistantControl(
              'settings',
              (key) => RealmIconButton(
                key: key,
                tooltip: 'Who answers?',
                icon: const Icon(RealmIcons.settings),
                onPressed: () => _setUp(choice),
              ),
            ),
          ],
        ],
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: switch (state) {
            AssistantLoading() => const Center(child: RealmSpinner()),
            AssistantNotSetUp() => _intro(),
            final AssistantReady ready => _conversation(ready),
          },
        ),
      ),
    );
  }

  Widget _intro() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          const Text(
            'Ask something in your own words, and an AI answers from your '
            'notes. Each answer shows the notes that it is from.',
          ),
          const Text(
            'You choose which one: a model on this device, or a service with '
            'your own key. This device finds the few notes that fit, and sends '
            'parts of them straight to it. The server of this app sees neither '
            'your questions nor your key.',
          ),
          assistantControl(
            'set_up',
            (key) => RealmButton(
              key: key,
              onPressed: () => _setUp(null),
              child: const Text('Choose who answers'),
            ),
          ),
        ],
      ),
    ),
  );

  /// All of it scrolls, except for the field: on a small phone with its keyboard
  /// open, there is not much room.
  Widget _conversation(AssistantReady ready) => Column(
    crossAxisAlignment: .stretch,
    children: [
      Expanded(
        child: Align(
          alignment: .topCenter,
          // In reverse, so that it stays at the newest. A short one is at the
          // top.
          child: ListView(
            reverse: true,
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              _reach(ready.choice),
              if (ready.isTemporary)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'This device keeps your choice and your key only until you '
                    'close this page.',
                    key: const ValueKey('grimoire_ai_temporary'),
                    style: context.texts.small,
                  ),
                ),
              if (ready.exchanges.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Ask something that is in your notes, such as "What did I '
                    'plan for the garden?"',
                  ),
                ),
              for (final (index, exchange)
                  in ready.exchanges.indexed.toList().reversed)
                _exchange(
                  ready,
                  exchange,
                  index,
                  isLast: index == ready.exchanges.length - 1,
                ),
            ],
          ),
        ),
      ),
      _input(ready),
    ],
  );

  /// What the model may read.
  Widget _reach(AiChoice choice) => StreamBuilder(
    stream: widget.notes.changes,
    builder: (context, _) {
      final all = widget.notes.notes;
      final open = all.where((note) => !note.excludeFromCloudAi).length;
      final name = atStart(choice.reader);
      final isCloud = choice.trustTier == .optInByokCloud;
      return Wrap(
        crossAxisAlignment: .center,
        spacing: 8,
        children: [
          Text(
            isCloud
                ? '$name may read $open of your ${all.length} '
                      '${all.length == 1 ? 'note' : 'notes'}.'
                : '$name may read all your notes.',
            key: const ValueKey('grimoire_ai_reach'),
            style: context.texts.small,
          ),
          if (isCloud && all.isNotEmpty)
            assistantControl(
              'choose_notes',
              (key) => RealmButton.quiet(
                key: key,
                onPressed: () => _chooseNotes(choice),
                child: const Text('Choose notes'),
              ),
            ),
        ],
      );
    },
  );

  Widget _exchange(
    AssistantReady ready,
    Exchange exchange,
    int index, {
    required bool isLast,
  }) {
    final colors = context.colors;
    final Exchange(:question, :outcome) = exchange;
    return Padding(
      key: ValueKey('grimoire_ai_exchange_$index'),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.brandSoft,
                borderRadius: Leaf.card,
              ),
              child: Padding(
                padding: const .symmetric(horizontal: 16, vertical: 12),
                child: Semantics(
                  label: 'You asked',
                  child: RealmSelectableText(
                    question,
                    style: context.texts.body.copyWith(
                      color: colors.onBrandSoft,
                    ),
                  ),
                ),
              ),
            ),
          ),
          ...switch (outcome) {
            Searching() => [_waiting('Looking for notes that fit…')],
            Reading(:final sources) => [
              _waiting(
                sources.length == 1
                    ? 'Reading 1 note…'
                    : 'Reading ${sources.length} notes…',
              ),
            ],
            final Answered answered => _answer(ready, answered, index, isLast),
            NothingFound() => _nothing(ready.choice, isLast),
            Failed(:final problem) => [
              ProblemText(
                explainProblem(
                  problem,
                  ready.choice.access,
                  pageOrigin: widget.pageOrigin,
                ),
              ),
              if (isLast)
                assistantControl(
                  'retry',
                  (key) => RealmButton.quiet(
                    key: key,
                    icon: const Icon(RealmIcons.refresh),
                    onPressed: _cubit.retry,
                    child: const Text('Try again'),
                  ),
                ),
            ],
          },
        ],
      ),
    );
  }

  Widget _waiting(String text) => Wrap(
    crossAxisAlignment: .center,
    spacing: 12,
    children: [
      const RealmSpinner(size: 20),
      Semantics(liveRegion: true, child: Text(text)),
      assistantControl(
        'cancel',
        (key) => RealmButton.quiet(
          key: key,
          onPressed: _cancel,
          child: const Text('Cancel'),
        ),
      ),
    ],
  );

  List<Widget> _answer(
    AssistantReady ready,
    Answered answered,
    int index,
    bool isLast,
  ) {
    final Answered(:text, :sources, :cited) = answered;
    Widget chips(bool Function(int source) shows) => Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (source, (:noteId, :title)) in sources.indexed)
          if (shows(source))
            assistantControl(
              'source_${index}_$source',
              (key) => RealmChip.action(
                key: key,
                tooltip: 'Open this note',
                onPressed: () => Navigator.pop(context, noteId),
                child: Text(
                  '${source + 1} · $title',
                  maxLines: 1,
                  overflow: .ellipsis,
                ),
              ),
            ),
      ],
    );
    return [
      Semantics(
        liveRegion: isLast,
        label: 'Answer',
        child: RealmSelectableText(text),
      ),
      if (cited.isNotEmpty) chips(cited.contains),
      if (cited.length < sources.length) ...[
        Text(
          cited.isEmpty
              ? 'It names no note. It has read parts of:'
              : 'It has also read parts of:',
          style: context.texts.small,
        ),
        chips((source) => !cited.contains(source)),
      ],
    ];
  }

  List<Widget> _nothing(AiChoice choice, bool isLast) {
    final isCloud = choice.trustTier == .optInByokCloud;
    final hidden = widget.notes.notes.any((note) => note.excludeFromCloudAi);
    return [
      Semantics(
        liveRegion: isLast,
        child: Text(
          isCloud && hidden
              ? 'None of the notes that ${choice.reader} may read fits. You can '
                    'let it read more of them.'
              : 'None of your notes fits. Try other words.',
          key: const ValueKey('grimoire_ai_nothing'),
        ),
      ),
    ];
  }

  Widget _input(AssistantReady ready) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: Row(
      crossAxisAlignment: .end,
      spacing: 8,
      children: [
        Expanded(
          child: assistantControl(
            'question',
            (key) => RealmTextField(
              key: key,
              controller: _question,
              focusNode: _focus,
              label: 'Your question',
              minLines: 1,
              maxLines: 4,
              textInputAction: .send,
              textCapitalization: .sentences,
              inputFormatters: [
                LengthLimitingTextInputFormatter(_longestQuestion),
              ],
              onSubmitted: (_) => _ask(),
            ),
          ),
        ),
        assistantControl(
          'send',
          (key) => RealmIconButton.main(
            key: key,
            tooltip: 'Ask',
            icon: const Icon(RealmIcons.send),
            onPressed: ready.isWaiting ? null : _ask,
          ),
        ),
      ],
    ),
  );
}
