import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers

/// Asks the player for a picture. The other side is `device_pictures.dart`.
final class PicturePicker {
  private let channel: FlutterMethodChannel
  private var isOpen = false

  init(messenger: FlutterBinaryMessenger, window: NSWindow) {
    channel = FlutterMethodChannel(name: "corsair/pictures", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self, weak window] call, result in
      guard call.method == "pick" else { return result(FlutterMethodNotImplemented) }
      // The app goes on while the panel is open, and could ask again.
      guard let self, let window, !self.isOpen else { return result(nil) }
      self.isOpen = true
      let panel = NSOpenPanel()
      panel.message = "Choose a picture"
      panel.allowedContentTypes = [.png, .jpeg, .webP, .gif, .bmp]
      panel.beginSheetModal(for: window) { answer in
        self.isOpen = false
        result(answer == .OK ? panel.url?.path : nil)
      }
    }
  }
}
