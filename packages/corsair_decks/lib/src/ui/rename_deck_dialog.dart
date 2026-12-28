import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Asks for another name than [name] for the open deck. Gives `null` if the
/// player keeps the old one.
Future<String?> showRenameDeckDialog(
  BuildContext context, {
  required String name,
}) => showRealmDialog<String>(
  context: context,
  builder: (_) => _RenameDeckDialog(name: name),
);

class _RenameDeckDialog extends StatefulWidget {
  const _RenameDeckDialog({required this.name});

  final String name;

  @override
  State<_RenameDeckDialog> createState() => _RenameDeckDialogState();
}

class _RenameDeckDialogState extends State<_RenameDeckDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.name,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish() {
    final name = _controller.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }

  @override
  Widget build(BuildContext context) => RealmDialog(
    title: const Text('Rename deck'),
    content: Semantics(
      identifier: 'corsair_decks_name_field',
      child: RealmTextField(
        key: const ValueKey('corsair_decks_name_field'),
        controller: _controller,
        autofocus: true,
        label: 'Deck name',
        onSubmitted: (_) => _finish(),
      ),
    ),
    actions: [
      RealmButton.quiet(
        key: const ValueKey('corsair_decks_rename_cancel'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      Semantics(
        identifier: 'corsair_decks_rename_confirm',
        child: RealmButton(
          key: const ValueKey('corsair_decks_rename_confirm'),
          onPressed: _finish,
          child: const Text('Rename'),
        ),
      ),
    ],
  );
}
