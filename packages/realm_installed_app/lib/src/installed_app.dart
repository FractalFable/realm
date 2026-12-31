/// The app that runs, if its launcher installed it.
abstract interface class InstalledApp {
  /// Where the file came from that installed it, or `null` if that did not say.
  Uri? get server;

  /// Tells the launcher that this version works, and deletes the ones that are
  /// not needed any more. Call it once people can see the app.
  Future<void> hasStarted();

  /// Gets the version that [server] has, if it is newer. Returns whether there
  /// is a newer one, complete, for the next start.
  ///
  /// Throws if there is no connection, no room, or anything wrong with it. Then
  /// nothing has changed.
  Future<bool> update();

  /// Lets the launcher start the newest version once this one has ended. The
  /// caller has to end it. Returns whether the launcher could be started.
  Future<bool> startAgain();
}
