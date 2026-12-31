import Cocoa
import FlutterMacOS

/// Fills the screen and closes the app. The other side is `app_window.dart`.
///
/// The player can also fill the screen with the green button or the menu, so
/// this tells the app each time that it changes.
final class WindowControls: NSObject, NSWindowDelegate {
  private let channel: FlutterMethodChannel
  private weak var window: NSWindow?

  /// What was asked for last. The window takes a moment to get there, and does
  /// not listen meanwhile.
  private var isWanted = false
  private var isChanging = false

  init(messenger: FlutterBinaryMessenger, window: NSWindow) {
    channel = FlutterMethodChannel(name: "corsair/window", binaryMessenger: messenger)
    self.window = window
    super.init()
    window.collectionBehavior.insert(.fullScreenPrimary)
    window.delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setFullscreen":
        guard let self, let value = call.arguments as? Bool else {
          return result(FlutterError(code: "not_changed", message: nil, details: nil))
        }
        self.isWanted = value
        self.change()
        result(nil)
      case "close":
        result(nil)
        // The app can still ask about unsaved changes.
        NSApp.terminate(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private var isFilled: Bool { window?.styleMask.contains(.fullScreen) ?? false }

  private func change() {
    guard !isChanging, isFilled != isWanted else { return }
    isChanging = true
    window?.toggleFullScreen(nil)
  }

  private func begin(_ value: Bool) {
    // Otherwise it was the player, not the app.
    if !isChanging { isWanted = value }
    isChanging = true
  }

  private func end() {
    isChanging = false
    if isFilled == isWanted {
      channel.invokeMethod("fullscreenChanged", arguments: isWanted)
    } else {
      // Not from within the call that says that it is done.
      DispatchQueue.main.async { self.change() }
    }
  }

  private func fail() {
    isChanging = false
    isWanted = isFilled
    channel.invokeMethod("fullscreenFailed", arguments: isWanted)
  }

  func windowWillEnterFullScreen(_ notification: Notification) { begin(true) }
  func windowDidEnterFullScreen(_ notification: Notification) { end() }
  func windowWillExitFullScreen(_ notification: Notification) { begin(false) }
  func windowDidExitFullScreen(_ notification: Notification) { end() }
  func windowDidFailToEnterFullScreen(_ window: NSWindow) { fail() }
  func windowDidFailToExitFullScreen(_ window: NSWindow) { fail() }

  /// Quits instead, because only then the app is asked, and a window that is
  /// closed already could not show the question.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }
}
