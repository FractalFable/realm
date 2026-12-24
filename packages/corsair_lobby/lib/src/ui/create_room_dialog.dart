import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:material_ui/material_ui.dart';

/// User choices collected by [showCreateRoomDialog].
@immutable
class const CreateRoomDraft({
  required final String title,
  required final RoomVisibility visibility,
  required final bool allowSpectators,
});

/// Opens the modal dialog for configuring a new multiplayer room.
Future<CreateRoomDraft?> showCreateRoomDialog(BuildContext context) =>
    showDialog<CreateRoomDraft>(
      context: context,
      builder: (_) => const _CreateRoomDialog(),
    );

class _CreateRoomDialog extends StatefulWidget {
  const _CreateRoomDialog();

  @override
  State<_CreateRoomDialog> createState() => _CreateRoomDialogState();
}

class _CreateRoomDialogState extends State<_CreateRoomDialog> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  RoomVisibility _visibility = .publicRoom;
  bool _allowSpectators = true;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    Navigator.of(context).pop(
      CreateRoomDraft(
        title: _titleController.text.trim(),
        visibility: _visibility,
        allowSpectators: _allowSpectators,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('corsair_lobby_create_dialog'),
    scrollable: true,
    title: const Text('Create Room'),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 16,
        children: [
          Semantics(
            label: 'Room title',
            child: TextFormField(
              key: const ValueKey('corsair_lobby_room_title_field'),
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Room title',
                hintText: 'Friendly Skirmish',
                border: OutlineInputBorder(),
              ),
              textInputAction: .done,
              maxLength: 48,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter a room title.';
                }
                return null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
          ),
          Column(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Text('Visibility', style: Theme.of(context).textTheme.labelLarge),
              Semantics(
                label: 'Room visibility',
                child: SegmentedButton<RoomVisibility>(
                  key: const ValueKey('corsair_lobby_room_visibility'),
                  segments: const [
                    ButtonSegment<RoomVisibility>(
                      value: .publicRoom,
                      label: Text('Public'),
                      icon: Icon(Icons.public),
                    ),
                    ButtonSegment<RoomVisibility>(
                      value: .privateRoom,
                      label: Text('Private'),
                      icon: Icon(Icons.lock_outline),
                    ),
                  ],
                  selected: {_visibility},
                  onSelectionChanged: (selection) =>
                      setState(() => _visibility = selection.first),
                ),
              ),
            ],
          ),
          Semantics(
            label: 'Allow spectators',
            child: SwitchListTile(
              key: const ValueKey('corsair_lobby_allow_spectators_switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Allow Spectators'),
              subtitle: const Text('Let other players watch this match live.'),
              value: _allowSpectators,
              onChanged: (value) => setState(() => _allowSpectators = value),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        key: const ValueKey('corsair_lobby_create_cancel_button'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('corsair_lobby_create_confirm_button'),
        onPressed: _submit,
        child: const Text('Create'),
      ),
    ],
  );
}
