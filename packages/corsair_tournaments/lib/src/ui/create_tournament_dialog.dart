import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// What the host wants.
@immutable
class const TournamentDraft({
  required final String name,

  /// As in [CreateTournamentRequest.bracketSize].
  required final int? bracketSize,

  /// Whether the host plays, too.
  required final bool isPlaying,
});

/// Asks for all that a new tournament needs.
Future<TournamentDraft?> showCreateTournamentDialog(BuildContext context) =>
    showRealmDialog(
      context: context,
      canDismiss: false,
      builder: (_) => const _CreateTournamentDialog(),
    );

class const _CreateTournamentDialog() extends StatefulWidget {
  @override
  State<_CreateTournamentDialog> createState() =>
      _CreateTournamentDialogState();
}

class _CreateTournamentDialogState extends State<_CreateTournamentDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  int? _bracketSize;
  bool _isPlaying = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.of(context).pop(
        TournamentDraft(
          name: _name.text.trim(),
          bracketSize: _bracketSize,
          isPlaying: _isPlaying,
        ),
      );
    }
  }

  String get _bracketText => switch (_bracketSize) {
    null =>
      'As at a real tournament: none for up to 8 players, the best 2 of up to '
          '16, the best 4 of up to 32, and the best 8 of more.',
    0 => 'The best record after the rounds wins.',
    final size =>
      'After the rounds, the best $size play on, and two of three games win. '
          'With fewer players, the bracket gets smaller.',
  };

  @override
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_tournament_create_dialog'),
    maxWidth: 520,
    fillsWidth: true,
    title: const Text('New Tournament'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          Semantics(
            identifier: 'corsair_tournament_name',
            child: RealmTextField(
              key: const ValueKey('corsair_tournament_name'),
              controller: _name,
              label: 'Name',
              hint: 'Friday Night',
              maxLength: 60,
              textInputAction: .done,
              validator: (name) => checkTournamentName(name ?? ''),
              onSubmitted: (_) => _submit(),
            ),
          ),
          Choices(
            title: 'Bracket at the end',
            name: 'corsair_tournament_bracket',
            choices: bracketChoices(),
            chosen: _bracketSize,
            onChosen: (size) => setState(() => _bracketSize = size),
            text: _bracketText,
          ),
          Semantics(
            identifier: 'corsair_tournament_host_plays',
            child: RealmSwitchTile(
              key: const ValueKey('corsair_tournament_host_plays'),
              padding: .zero,
              title: const Text('I play, too'),
              subtitle: Text(
                _isPlaying
                    ? 'You choose your deck next.'
                    : 'You only start it and look after it.',
              ),
              value: _isPlaying,
              onChanged: (value) => setState(() => _isPlaying = value),
            ),
          ),
        ],
      ),
    ),
    actions: [
      NamedButton(
        name: 'corsair_tournament_create_cancel',
        label: 'Cancel',
        kind: RealmButton.quiet,
        onPressed: () => Navigator.of(context).pop(),
      ),
      NamedButton(
        name: 'corsair_tournament_create_confirm',
        label: _isPlaying ? 'Choose a Deck' : 'Open Sign-up',
        kind: RealmButton.new,
        onPressed: _submit,
      ),
    ],
  );
}

/// The sizes that a bracket can have with so many [players], as [Choices].
List<(int?, String, String)> bracketChoices({int? players}) => [
  (null, 'usual', 'Usual'),
  (0, 'none', 'None'),
  for (final size in TournamentRules.bracketSizes)
    if (players == null || size <= players) (size, '$size', 'Best $size'),
];

/// One of several [choices] for a new tournament, each with its value, its name
/// for tests, and its label.
class const Choices<T>({
  required final String title,

  /// What the names of the [choices] begin with.
  required final String name,
  required final List<(T, String, String)> choices,
  required final T chosen,
  required final ValueChanged<T> onChosen,

  /// What the one that is [chosen] means.
  final String? text,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .start,
    spacing: 4,
    children: [
      Text(title, style: context.texts.label),
      Wrap(
        spacing: 8,
        children: [
          for (final (value, key, label) in choices)
            named(
              '${name}_$key',
              (key) => RealmChip(
                key: key,
                selected: value == chosen,
                onSelected: (_) => onChosen(value),
                child: Text(label),
              ),
            ),
        ],
      ),
      if (text case final text?) Text(text, style: context.texts.small),
    ],
  );
}
