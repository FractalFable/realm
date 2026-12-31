import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var parts: [AnyObject] = []

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    let messenger = flutterViewController.engine.binaryMessenger
    parts = [
      SoundPlayer(messenger: messenger),
      PicturePicker(messenger: messenger, window: self),
      WindowControls(messenger: messenger, window: self),
    ]

    super.awakeFromNib()
  }
}
