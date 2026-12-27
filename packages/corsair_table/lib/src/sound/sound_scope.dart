import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/table_state.dart';
import '../ui/table_effects.dart';
import 'game_sounds.dart';
import 'table_sound.dart';

/// Gives [sounds] to every table in [child], and lets each control be heard when
/// it is pressed. Goes around the whole app, so that dialogs are in it, too.
/// A table without this is silent.
class const SoundScope({
  required final GameSounds sounds,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  /// The sounds of the app, or `null` if it has none. [context] is built again
  /// when the player changes how loud they are.
  static GameSounds? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Sounds>()?.notifier;

  /// Plays [sound] now, if the app has sounds.
  static void play(BuildContext context, TableSound sound) =>
      _find(context)?.play(sound);

  static GameSounds? _find(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Sounds>()?.notifier;

  @override
  State<SoundScope> createState() => _SoundScopeState();
}

class _SoundScopeState extends State<SoundScope> {
  @override
  void initState() {
    super.initState();
    // The app is seen first. The sounds are small, and there in time then.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.sounds.prepare();
    });
  }

  @override
  Widget build(BuildContext context) => _Sounds(
    notifier: widget.sounds,
    child: PressListener(
      onPress: () => widget.sounds.play(.tap),
      child: widget.child,
    ),
  );
}

class const _Sounds({required GameSounds super.notifier, required super.child})
    extends InheritedNotifier<GameSounds>;

/// Plays what is heard when [active] changes.
class const TableSounds({
  required final TableActive active,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<TableSounds> createState() => _TableSoundsState();
}

class _TableSoundsState extends State<TableSounds> {
  GameSounds? _sounds;

  @override
  void initState() {
    super.initState();
    _sounds = SoundScope._find(context);
    // It takes a while to build a table. This is heard when it can be seen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _play(tableSoundsAtStart(widget.active));
    });
  }

  @override
  void didUpdateWidget(TableSounds oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.active;
    final after = widget.active;
    if (identical(before, after)) return;
    // Such as another place in a replay, or another match.
    if (!identical(before.projectedState, after.projectedState) &&
        !goesOnFrom(before, after)) {
      _sounds?.forgetWaiting();
    }
    _play(tableSoundsBetween(before, after));
  }

  @override
  void dispose() {
    _sounds?.forgetWaiting();
    super.dispose();
  }

  void _play(List<TimedSound> heard) {
    for (final (:sound, :after) in heard) {
      _sounds?.play(sound, after: after);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Lets the player choose how loud [sounds] are.
Future<void> showSoundDialog(BuildContext context, GameSounds sounds) =>
    showRealmDialog(
      context: context,
      builder: (_) => _SoundDialog(sounds: sounds),
    );

class const _SoundDialog({required final GameSounds sounds})
    extends StatefulWidget {
  @override
  State<_SoundDialog> createState() => _SoundDialogState();
}

class _SoundDialogState extends State<_SoundDialog> {
  Timer? _sample;

  @override
  void dispose() {
    _sample?.cancel();
    super.dispose();
  }

  void _setVolume(int volume) {
    widget.sounds.volume = volume;
    // Once, when the finger rests.
    _sample?.cancel();
    _sample = Timer(
      const Duration(milliseconds: 150),
      () => widget.sounds.play(.play),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.sounds,
    builder: (context, _) {
      final GameSounds(:isOn, :volume) = widget.sounds;
      return RealmDialog(
        key: const ValueKey('corsair_sound_dialog'),
        maxWidth: 400,
        fillsWidth: true,
        title: const Text('Sound'),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Semantics(
              identifier: 'corsair_sound_switch',
              child: RealmSwitchTile(
                key: const ValueKey('corsair_sound_switch'),
                padding: .zero,
                title: const Text('Play sounds'),
                value: isOn,
                onChanged: (value) => widget.sounds.isOn = value,
              ),
            ),
            const Text('Volume'),
            Semantics(
              identifier: 'corsair_sound_volume',
              child: RealmSlider(
                key: const ValueKey('corsair_sound_volume'),
                label: 'Volume',
                value: volume,
                max: GameSounds.maxVolume,
                onChanged: isOn ? _setVolume : null,
              ),
            ),
          ],
        ),
        actions: [
          Semantics(
            identifier: 'corsair_sound_close',
            child: RealmButton(
              key: const ValueKey('corsair_sound_close'),
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ),
        ],
      );
    },
  );
}
