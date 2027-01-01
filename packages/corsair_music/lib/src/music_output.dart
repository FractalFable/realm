/// What happens to a song without the app asking for it.
enum MusicEvent {
  ended,

  /// It cannot be played.
  failed,

  /// Somebody used the keys of the keyboard for it, for example.
  paused,
  resumed,
}

/// Plays one song at a time.
abstract interface class MusicOutput {
  /// Hears what happens to the song that plays now, never to one before.
  void Function(MusicEvent event)? onEvent;

  /// Plays what is at [place] from its start, instead of what plays now.
  /// [volume] is between 0 and 1.
  void play(String place, {required double volume});

  void pause();
  void resume();

  /// Ends the song. It cannot go on after this.
  void stop();

  /// Changes how loud it is, between 0 and 1.
  void setVolume(double value);
}
