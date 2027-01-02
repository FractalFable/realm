import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_catalog/corsair_catalog.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_decks/corsair_decks.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_music/corsair_music.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'app_version.dart';
import 'app_window.dart';
import 'features_page.dart';
import 'patch_notes.dart';
import 'sync_views.dart';
import 'updates/app_updates.dart';

/// Opens the music from a control in [context], or `null` where the app cannot
/// play any.
void Function(BuildContext context)? musicOpener(BuildContext context) =>
    switch (MusicScope.maybeOf(context)) {
      final player? => (context) => unawaited(showMusicDialog(context, player)),
      null => null,
    };

/// Opens everything that the player can set for this device. Each change counts
/// at once. [catalog] has the words for the keyboard shortcuts.
///
/// Without [onOpenBackup], such as during a match, there is no backup.
Future<void> showSettingsPage(
  BuildContext context, {
  required CardCatalog catalog,
  void Function(BuildContext context)? onOpenBackup,
}) => showRealmPage(
  // A page keeps the colors around what opens it, and the menu of a match is on
  // ink. From here it has those of the app, also when the player changes them.
  context: Navigator.of(context, rootNavigator: true).context,
  canDismiss: true,
  builder: (_) => _SettingsPage(catalog: catalog, onOpenBackup: onOpenBackup),
);

class const _SettingsPage({
  required final CardCatalog catalog,
  required final void Function(BuildContext context)? onOpenBackup,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final looks = LookScope.maybeOf(context);
    final sounds = SoundScope.maybeOf(context);
    final window = AppWindowScope.maybeOf(context);
    final sharing = MatchSharingScope.maybeOf(context);
    final progress = AccountProgressScope.maybeOf(context);
    final first = [
      if (window != null)
        _Section(
          title: 'Window',
          children: [
            named(
              'corsair_settings_fullscreen',
              (key) => RealmSwitchTile(
                key: key,
                padding: .zero,
                title: const Text('Fullscreen'),
                subtitle: Text(
                  '${AppWindow.fullscreenKeys} does the same on every page.',
                ),
                value: window.isFullscreen,
                onChanged: (value) => unawaited(window.setFullscreen(value)),
              ),
            ),
            _Link(
              id: 'corsair_settings_quit',
              title: 'Close the app',
              icon: RealmIcons.close,
              opensPage: false,
              onPressed: () => unawaited(window.close()),
            ),
          ],
        ),
      if (looks != null)
        _Section(
          title: 'Appearance',
          children: [
            AppLookOptions(looks: looks),
            _Link(
              id: 'corsair_settings_looks',
              title: 'Look of the table',
              subtitle:
                  'Playmats, sleeves, signs on cards, the attack arrow, the '
                  'glow, particles, and your own pictures for cards',
              icon: RealmIcons.palette,
              onPressed: () => unawaited(
                showLooksPage(
                  context,
                  looks,
                  catalog: catalog,
                  pickLeader: (context, leaders) => showLeaderPickerDialog(
                    context,
                    catalog: catalog,
                    selectedLeaderId: '',
                    leaders: leaders,
                  ),
                ),
              ),
            ),
          ],
        ),
      if (looks != null)
        _Section(
          title: 'Layout of the table',
          children: [TableLayoutOptions(looks: looks)],
        ),
      if (looks != null)
        _Section(
          title: 'Confirm before it counts',
          children: [TapChoiceOptions(looks: looks, catalog: catalog)],
        ),
    ];
    final second = [
      if (looks != null)
        _Section(
          title: 'Giving ${catalog.words.energy}',
          children: [
            EnergyGivingOptions(looks: looks, label: catalog.words.energy),
          ],
        ),
      if (looks != null)
        _Section(
          title: 'New and returned ${catalog.words.energy}',
          children: [
            EnergyMoveOptions(looks: looks, label: catalog.words.energy),
          ],
        ),
      if (looks != null)
        _Section(
          title: 'Card animations',
          children: [
            // This page is not below what draws the pictures elsewhere.
            CardArtScope(
              builder: (context, card, fallback) => CorsairCardArt(
                card: card,
                tint: CardArtTint.maybeOf(context),
                catalog: catalog,
                fallback: fallback,
              ),
              child: MomentOptions(looks: looks, catalog: catalog),
            ),
          ],
        ),
      if (sounds != null)
        _Section(
          title: 'Sound',
          children: [
            SoundOptions(sounds: sounds),
            if (musicOpener(context) case final onOpen?)
              _Link(
                id: 'corsair_settings_music',
                title: 'Music',
                subtitle: 'What plays in the background, and how loud',
                icon: RealmIcons.musicNotes,
                onPressed: () => onOpen(context),
              ),
          ],
        ),
      if (sharing != null)
        _Section(
          title: 'Spectators',
          children: [MatchSharingOption(sharing: sharing)],
        ),
      _Section(
        title: 'More',
        children: [
          if (progress != null) AccountProgressTile(progress: progress),
          if (onOpenBackup case final onOpen?)
            _Link(
              id: 'corsair_settings_backup',
              title: 'Back up and restore',
              subtitle: 'Decks, matches, and progress on this device',
              icon: RealmIcons.save,
              onPressed: () => onOpen(context),
            ),
          if (AppUpdatesScope.maybeOf(context)?.saveWindowsApp case final save?)
            _Link(
              id: 'corsair_settings_windows_app',
              title: 'Get the app for Windows',
              subtitle: 'In a window of its own. It updates itself',
              icon: RealmIcons.save,
              opensPage: false,
              onPressed: save,
            ),
          // A phone has no keyboard.
          if (MediaQuery.sizeOf(context).width >= 600)
            _Link(
              id: 'corsair_settings_shortcuts',
              title: 'Keyboard shortcuts',
              subtitle: 'For the table',
              icon: RealmIcons.keyboard,
              onPressed: () =>
                  unawaited(showShortcutsHelpDialog(context, catalog: catalog)),
            ),
          _Link(
            id: 'corsair_settings_features',
            title: 'Everything you can do',
            subtitle: 'Also what is easy to miss, such as gestures',
            icon: RealmIcons.star,
            onPressed: () =>
                unawaited(showFeaturesPage(context, words: catalog.words)),
          ),
          if (AppPatchNotesScope.maybeOf(context) case final patchNotes?)
            _Link(
              id: 'corsair_settings_patch_notes',
              title: 'Patch notes',
              subtitle: 'Version ${patchNotes.version}',
              icon: RealmIcons.info,
              onPressed: () => unawaited(
                showPatchNotesPage(context, patchNotes, words: catalog.words),
              ),
            )
          else if (appVersion case final version?)
            RealmTile(
              key: const ValueKey('corsair_settings_version'),
              padding: .zero,
              leading: const Icon(RealmIcons.info),
              title: const Text('Version'),
              subtitle: Text(version),
            ),
        ],
      ),
    ];
    return RealmPage(
      key: const ValueKey('corsair_settings_page'),
      topBar: RealmTopBar(
        leading: named(
          'corsair_settings_back',
          (key) => RealmBackButton(key: key),
        ),
        title: const Text('Settings'),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final isWide =
              box.maxWidth >=
              840 * MediaQuery.textScalerOf(context).scale(10) / 10;
          return SingleChildScrollView(
            padding: EdgeInsets.all(isWide ? 24 : 16),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isWide ? 1200 : 640),
                child: isWide
                    ? Row(
                        crossAxisAlignment: .start,
                        spacing: 24,
                        children: [
                          Expanded(child: _column(first)),
                          Expanded(child: _column(second)),
                        ],
                      )
                    : _column([...first, ...second]),
              ),
            ),
          );
        },
      ),
    );
  }

  static Widget _column(List<Widget> sections) =>
      Column(crossAxisAlignment: .stretch, spacing: 16, children: sections);
}

/// What belongs together, below its [title].
class const _Section({
  required final String title,
  required final List<Widget> children,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => RealmCard(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Semantics(header: true, child: Text(title, style: context.texts.title)),
        ...children,
      ],
    ),
  );
}

/// A row that does something, mostly opening a page or a dialog.
class const _Link({
  required final String id,
  required final String title,
  required final IconData icon,
  required final VoidCallback onPressed,
  final String? subtitle,
  final bool opensPage = true,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => named(
    id,
    (key) => RealmTile(
      key: key,
      padding: .zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: switch (subtitle) {
        final text? => Text(text),
        null => null,
      },
      trailing: opensPage ? const Icon(RealmIcons.chevronRight) : null,
      onPressed: onPressed,
    ),
  );
}
