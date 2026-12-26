import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// User choices collected by [showCreateRoomDialog].
@immutable
class const CreateRoomDraft({
  required final String title,
  required final RoomVisibility visibility,
  required final bool allowSpectators,
});

/// Opens the modal dialog for configuring a new multiplayer room.
Future<CreateRoomDraft?> showCreateRoomDialog(BuildContext context) =>
    showRealmDialog<CreateRoomDraft>(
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
  Widget build(BuildContext context) => RealmDialog(
    key: const ValueKey('corsair_lobby_create_dialog'),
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
            child: RealmTextField(
              key: const ValueKey('corsair_lobby_room_title_field'),
              controller: _titleController,
              label: 'Room title',
              hint: 'Friendly Skirmish',
              textInputAction: .done,
              maxLength: 48,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter a room title.';
                }
                return null;
              },
              onSubmitted: (_) => _submit(),
            ),
          ),
          Column(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Text('Visibility', style: context.texts.label),
              Semantics(
                label: 'Room visibility',
                child: RealmSegments<RoomVisibility>(
                  key: const ValueKey('corsair_lobby_room_visibility'),
                  segments: const [
                    RealmSegment<RoomVisibility>(
                      value: .publicRoom,
                      child: Text('Public'),
                      icon: Icon(RealmIcons.globe),
                    ),
                    RealmSegment<RoomVisibility>(
                      value: .privateRoom,
                      child: Text('Private'),
                      icon: Icon(RealmIcons.lock),
                    ),
                  ],
                  selected: _visibility,
                  onSelected: (selection) =>
                      setState(() => _visibility = selection),
                ),
              ),
            ],
          ),
          Semantics(
            label: 'Allow spectators',
            child: RealmSwitchTile(
              key: const ValueKey('corsair_lobby_allow_spectators_switch'),
              padding: EdgeInsets.zero,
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
      RealmButton.quiet(
        key: const ValueKey('corsair_lobby_create_cancel_button'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      RealmButton(
        key: const ValueKey('corsair_lobby_create_confirm_button'),
        onPressed: _submit,
        child: const Text('Create'),
      ),
    ],
  );
}
