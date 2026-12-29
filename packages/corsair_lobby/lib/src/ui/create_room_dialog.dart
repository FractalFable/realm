import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Maximum allowed length for a room title entered in [showCreateRoomDialog].
const int createRoomTitleMaxLength = 48;

/// Quick-fill title suggestions shown in [showCreateRoomDialog].
const List<String> createRoomTitlePresets = [
  'Casual Skirmish',
  'Deck Testing',
  'Practice Match',
  'Best of 1',
];

/// Returns a concise lobby visibility description for [visibility].
String roomVisibilityDescription(RoomVisibility visibility) =>
    switch (visibility) {
      .publicRoom =>
        'Listed in the open Lobby so any player can join directly.',
      .privateRoom =>
        'Hidden from the public list — invite opponents with the 6-character '
            'room code.',
    };

/// Validates a room title entered in [showCreateRoomDialog].
String? validateCreateRoomTitle(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return 'Enter a room title.';
  }
  if (trimmed.length > createRoomTitleMaxLength) {
    return 'Room title must be $createRoomTitleMaxLength characters or fewer.';
  }
  return null;
}

/// User choices collected by [showCreateRoomDialog].
@immutable
class const CreateRoomDraft({
  required final String title,
  required final RoomVisibility visibility,
  required final bool allowSpectators,

  /// Whether both players may ask the bot for advice.
  final bool allowCoach = true,
});

/// Opens the modal dialog for configuring a new multiplayer room.
Future<CreateRoomDraft?> showCreateRoomDialog(
  BuildContext context, {
  String? initialTitle,
  RoomVisibility initialVisibility = .publicRoom,
  bool initialAllowSpectators = true,
}) => showRealmDialog<CreateRoomDraft>(
  context: context,
  builder: (_) => _CreateRoomDialog(
    initialTitle: initialTitle,
    initialVisibility: initialVisibility,
    initialAllowSpectators: initialAllowSpectators,
  ),
);

class _CreateRoomDialog extends StatefulWidget {
  const _CreateRoomDialog({
    this.initialTitle,
    this.initialVisibility = .publicRoom,
    this.initialAllowSpectators = true,
  });

  final String? initialTitle;
  final RoomVisibility initialVisibility;
  final bool initialAllowSpectators;

  @override
  State<_CreateRoomDialog> createState() => _CreateRoomDialogState();
}

class _CreateRoomDialogState extends State<_CreateRoomDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _titleController = TextEditingController(
    text: widget.initialTitle ?? '',
  );
  late RoomVisibility _visibility = widget.initialVisibility;
  late bool _allowSpectators = widget.initialAllowSpectators;
  bool _allowCoach = true;
  bool _hasSubmittedOnce = false;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _onTitleChanged(String _) {
    setState(() {});
    if (_hasSubmittedOnce) {
      _formKey.currentState?.validate();
    }
  }

  void _applyPreset(String preset) {
    _titleController.value = TextEditingValue(
      text: preset,
      selection: TextSelection.collapsed(offset: preset.length),
    );
    setState(() {});
    if (_hasSubmittedOnce) {
      _formKey.currentState?.validate();
    }
  }

  void _submit() {
    _hasSubmittedOnce = true;
    if (!_formKey.currentState!.validate()) {
      return;
    }
    Navigator.of(context).pop(
      CreateRoomDraft(
        title: _titleController.text.trim(),
        visibility: _visibility,
        allowSpectators: _allowSpectators,
        allowCoach: _allowCoach,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final rawTitle = _titleController.text;
    final trimmedTitle = rawTitle.trim();

    return RealmDialog(
      key: const ValueKey('corsair_lobby_create_dialog'),
      maxWidth: 460,
      fillsWidth: true,
      title: const Text('Create Room'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 16,
          children: [
            Column(
              crossAxisAlignment: .start,
              spacing: 8,
              children: [
                Semantics(
                  identifier: 'corsair_lobby_room_title_field',
                  label: 'Room title',
                  child: RealmTextField(
                    key: const ValueKey('corsair_lobby_room_title_field'),
                    controller: _titleController,
                    label: 'Room title',
                    hint: 'Friendly Skirmish',
                    helper:
                        '${rawTitle.length}/$createRoomTitleMaxLength '
                        'characters',
                    textInputAction: .done,
                    maxLength: createRoomTitleMaxLength,
                    validator: validateCreateRoomTitle,
                    onChanged: _onTitleChanged,
                    onSubmitted: (_) => _submit(),
                  ),
                ),
                Wrap(
                  key: const ValueKey('corsair_lobby_room_title_presets'),
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < createRoomTitlePresets.length; i++)
                      Semantics(
                        identifier: 'corsair_lobby_title_preset_$i',
                        child: RealmChip(
                          key: ValueKey('corsair_lobby_title_preset_$i'),
                          selected: trimmedTitle == createRoomTitlePresets[i],
                          onSelected: (_) =>
                              _applyPreset(createRoomTitlePresets[i]),
                          child: Text(createRoomTitlePresets[i]),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Column(
              crossAxisAlignment: .start,
              spacing: 8,
              children: [
                Text('Visibility', style: texts.label),
                Semantics(
                  identifier: 'corsair_lobby_room_visibility',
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
                Text(
                  roomVisibilityDescription(_visibility),
                  key: const ValueKey('corsair_lobby_room_visibility_hint'),
                  style: texts.small.copyWith(color: colors.inkSoft),
                ),
              ],
            ),
            Semantics(
              identifier: 'corsair_lobby_allow_spectators_switch',
              label: 'Allow spectators',
              child: RealmSwitchTile(
                key: const ValueKey('corsair_lobby_allow_spectators_switch'),
                padding: EdgeInsets.zero,
                title: const Text('Allow Spectators'),
                subtitle: Text(
                  _allowSpectators
                      ? 'Let other players watch this match live.'
                      : 'Only seated players can open the match table.',
                ),
                value: _allowSpectators,
                onChanged: (value) => setState(() => _allowSpectators = value),
              ),
            ),
            Semantics(
              identifier: 'corsair_lobby_allow_coach_switch',
              label: 'Allow the coach',
              child: RealmSwitchTile(
                key: const ValueKey('corsair_lobby_allow_coach_switch'),
                padding: EdgeInsets.zero,
                title: const Text('Allow the Coach'),
                subtitle: Text(
                  _allowCoach
                      ? 'Both players may ask the bot for advice. The other '
                            'one sees it.'
                      : 'Nobody gets advice from the bot.',
                ),
                value: _allowCoach,
                onChanged: (value) => setState(() => _allowCoach = value),
              ),
            ),
            _CreateRoomPreview(
              title: trimmedTitle,
              visibility: _visibility,
              allowSpectators: _allowSpectators,
              allowCoach: _allowCoach,
            ),
          ],
        ),
      ),
      actions: [
        Semantics(
          identifier: 'corsair_lobby_create_cancel_button',
          child: RealmButton.quiet(
            key: const ValueKey('corsair_lobby_create_cancel_button'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ),
        Semantics(
          identifier: 'corsair_lobby_create_confirm_button',
          child: RealmButton(
            key: const ValueKey('corsair_lobby_create_confirm_button'),
            onPressed: _submit,
            child: const Text('Create'),
          ),
        ),
      ],
    );
  }
}

class _CreateRoomPreview extends StatelessWidget {
  const _CreateRoomPreview({
    required this.title,
    required this.visibility,
    required this.allowSpectators,
    required this.allowCoach,
  });

  final String title;
  final RoomVisibility visibility;
  final bool allowSpectators;
  final bool allowCoach;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final hasTitle = title.isNotEmpty;

    return DecoratedBox(
      key: const ValueKey('corsair_lobby_create_preview'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 8,
          children: [
            Text(
              'Room Preview',
              style: texts.tiny.copyWith(color: colors.inkSoft),
            ),
            Text(
              hasTitle ? title : 'Untitled Room',
              key: const ValueKey('corsair_lobby_create_preview_title'),
              style: hasTitle
                  ? texts.name
                  : texts.name.copyWith(color: colors.inkSoft),
              overflow: .ellipsis,
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                switch (visibility) {
                  .publicRoom => const RealmTag(
                    key: ValueKey('corsair_lobby_create_preview_visibility'),
                    tone: .brand,
                    icon: Icon(RealmIcons.globe),
                    child: Text('Public listing'),
                  ),
                  .privateRoom => const RealmTag(
                    key: ValueKey('corsair_lobby_create_preview_visibility'),
                    tone: .attention,
                    icon: Icon(RealmIcons.lock),
                    child: Text('Invite code only'),
                  ),
                },
                if (allowSpectators)
                  const RealmTag(
                    key: ValueKey('corsair_lobby_create_preview_spectators'),
                    tone: .good,
                    icon: Icon(RealmIcons.eye),
                    child: Text('Spectators allowed'),
                  )
                else
                  const RealmTag(
                    key: ValueKey('corsair_lobby_create_preview_spectators'),
                    icon: Icon(RealmIcons.eyeSlash),
                    child: Text('Spectators off'),
                  ),
                if (!allowCoach)
                  const RealmTag(
                    key: ValueKey('corsair_lobby_create_preview_no_coach'),
                    icon: Icon(RealmIcons.robot),
                    child: Text('No coach'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
