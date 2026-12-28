import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/grimoire_workspace_cubit.dart';

/// Says where the last changes are.
class SavingStatus extends StatelessWidget {
  /// Creates the status for [saving].
  const SavingStatus(this.saving, {super.key});

  /// Where they are.
  final NoteSaving saving;

  @override
  Widget build(BuildContext context) {
    final (icon, tone, text) = switch (saving) {
      .saved => (RealmIcons.checkCircle, RealmTone.good, 'Saved'),
      .saving => (RealmIcons.clock, RealmTone.calm, 'Saving…'),
      .unsent => (
        RealmIcons.cloudSlash,
        RealmTone.attention,
        'No connection. Kept on this device, and sent later.',
      ),
      .unstored => (
        RealmIcons.warning,
        RealmTone.attention,
        'Not saved yet. Keep this page open.',
      ),
      .refused => (
        RealmIcons.warning,
        RealmTone.attention,
        'The server does not take this. A note may be too long.',
      ),
    };
    return Semantics(
      identifier: 'grimoire_saving_status',
      liveRegion: saving != .saving && saving != .saved,
      child: RealmTag(
        key: const ValueKey('grimoire_saving_status'),
        icon: Icon(icon),
        tone: tone,
        child: Text(text),
      ),
    );
  }
}
