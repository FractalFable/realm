import 'dart:async';

import 'package:corsair_art/corsair_art.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'music_player.dart';
import 'music_track.dart';

/// Gives [player] to every page in [child]. It is `null` where the app cannot
/// play music.
class const MusicScope({
  required final MusicPlayer? player,
  required super.child,
  super.key,
}) extends InheritedWidget {
  /// The player of the app, or `null` if there is none.
  static MusicPlayer? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MusicScope>()?.player;

  @override
  bool updateShouldNotify(MusicScope oldWidget) => player != oldWidget.player;
}

/// Shows what plays, with everything that the player can do about it.
Future<void> showMusicDialog(BuildContext context, MusicPlayer player) =>
    showRealmDialog(
      // The menu of a match is on ink, and this has the colors of the app.
      context: Navigator.of(context, rootNavigator: true).context,
      builder: (_) => _MusicDialog(player: player),
    );

class const _MusicDialog({required final MusicPlayer player})
    extends StatefulWidget {
  @override
  State<_MusicDialog> createState() => _MusicDialogState();
}

class _MusicDialogState extends State<_MusicDialog> {
  late final AppLifecycleListener _lifecycle;

  /// What came of the last files that the player has added.
  String? _news;

  MusicPlayer get _player => widget.player;

  @override
  void initState() {
    super.initState();
    unawaited(_player.refresh());
    // The player comes back from the folder, where there can be new songs.
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_player.refresh()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final (added: _, :refused) = await _player.add();
    if (!mounted) return;
    setState(
      () => _news = switch (refused) {
        0 => null,
        1 => 'This device has no room for one of the files.',
        _ => 'This device has no room for $refused of the files.',
      },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _player,
    builder: (context, _) => RealmDialog(
      key: const ValueKey('corsair_music_dialog'),
      title: const Text('Music'),
      fillsWidth: true,
      content: Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          _Controls(player: _player),
          if (_player.own.isNotEmpty && _player.bundled.isNotEmpty)
            named(
              'corsair_music_only_own',
              (key) => RealmSwitchTile(
                key: key,
                padding: .zero,
                title: const Text('Only my own songs'),
                value: _player.onlyOwn,
                onChanged: (value) => _player.onlyOwn = value,
              ),
            ),
          Column(
            crossAxisAlignment: .stretch,
            children: [
              for (final track in _player.queue)
                _Song(key: ValueKey(track.id), player: _player, track: track),
            ],
          ),
          // The dots of the paper would make small text hard to read.
          ColoredBox(
            color: context.colors.raised,
            child: Padding(
              padding: const .all(8),
              child: switch (_player.folder) {
                final folder? => RealmSelectionArea(
                  child: Text(
                    'Your own songs come from this folder: $folder',
                    style: context.texts.small,
                  ),
                ),
                null => Text(
                  'Songs that you add stay on this device. Nobody else hears them.',
                  style: context.texts.small,
                ),
              },
            ),
          ),
          if (_news case final news?)
            Semantics(
              liveRegion: true,
              child: Text(
                news,
                key: const ValueKey('corsair_music_news'),
                style: context.texts.body.copyWith(
                  color: context.colors.danger,
                ),
              ),
            ),
        ],
      ),
      actions: [
        named(
          'corsair_music_add',
          (key) => RealmButton.outline(
            key: key,
            icon: const Icon(RealmIcons.add),
            onPressed: () => unawaited(_add()),
            child: Text(
              _player.folder == null ? 'Add songs' : 'Open the folder',
            ),
          ),
        ),
        named(
          'corsair_music_close',
          (key) => RealmButton(
            key: key,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ),
      ],
    ),
  );
}

/// The song that plays, the buttons for it, and how loud it is.
class const _Controls({required final MusicPlayer player})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final MusicPlayer(:current, :isPlaying, :isStuck, :volume) = player;
    final canPlay = current != null;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            current == null
                ? 'There are no songs yet'
                : isStuck
                ? 'None of the songs can be played'
                : current.label,
            key: const ValueKey('corsair_music_current'),
            textAlign: .center,
            maxLines: 2,
            overflow: .ellipsis,
            style: context.texts.title,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: .center,
          spacing: 16,
          children: [
            named(
              'corsair_music_previous',
              (key) => RealmIconButton(
                key: key,
                tooltip: 'Previous song',
                icon: const Icon(RealmIcons.skipBack),
                onPressed: canPlay ? player.previous : null,
              ),
            ),
            named(
              'corsair_music_toggle',
              (key) => RealmIconButton.main(
                key: key,
                tooltip: isPlaying ? 'Pause' : 'Play',
                icon: Icon(isPlaying ? RealmIcons.pause : RealmIcons.play),
                onPressed: canPlay ? player.toggle : null,
              ),
            ),
            named(
              'corsair_music_next',
              (key) => RealmIconButton(
                key: key,
                tooltip: 'Next song',
                icon: const Icon(RealmIcons.skipForward),
                onPressed: canPlay ? player.next : null,
              ),
            ),
          ],
        ),
        Row(
          spacing: 12,
          children: [
            Icon(volume == 0 ? RealmIcons.speakerSlash : RealmIcons.speaker),
            Expanded(
              child: named(
                'corsair_music_volume',
                (key) => RealmSlider(
                  key: key,
                  label: 'Volume of the music',
                  value: volume,
                  max: MusicPlayer.maxVolume,
                  onChanged: (value) => player.volume = value,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class const _Song({
  required final MusicPlayer player,
  required final MusicTrack track,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final isCurrent = track == player.current;
    final about = player.isBroken(track)
        ? 'Cannot be played on this device'
        : track.artist;
    return named(
      'corsair_music_song_${track.id}',
      (key) => RealmTile(
        key: key,
        padding: const .symmetric(horizontal: 8),
        selected: isCurrent,
        leading: Icon(
          isCurrent && player.isPlaying
              ? RealmIcons.speaker
              : RealmIcons.musicNotes,
        ),
        title: Text(track.label),
        subtitle: about == null ? null : Text(about),
        trailing: track.isOwn && player.folder == null
            ? named(
                'corsair_music_remove_${track.file}',
                (key) => RealmIconButton(
                  key: key,
                  tooltip: 'Remove ${track.label}',
                  icon: const Icon(RealmIcons.delete),
                  onPressed: () => unawaited(player.remove(track)),
                ),
              )
            : null,
        onPressed: () => player.choose(track),
      ),
    );
  }
}
