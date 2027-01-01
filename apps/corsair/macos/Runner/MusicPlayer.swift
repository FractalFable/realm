import AVFoundation
import FlutterMacOS

/// Plays one long song at a time, straight from its file. The other side is
/// `DeviceMusicOutput` in `packages/corsair_music`.
final class MusicPlayer: NSObject, AVAudioPlayerDelegate {
  private let channel: FlutterMethodChannel
  /// New for each song, so that nothing that comes late from one counts for the next.
  private var player: AVAudioPlayer?
  /// What `state` answers: "stopped", "playing", "ended", or "failed" with a reason.
  private var state = "stopped"

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "corsair/music", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.answer(call, result)
    }
  }

  private func answer(_ call: FlutterMethodCall, _ result: FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    let volume = arguments?["volume"] as? Double
    switch call.method {
    case "state":
      result(state)
    case "play":
      stop()
      guard let file = arguments?["file"] as? String, let volume else {
        return result(FlutterError(code: "not_played", message: nil, details: nil))
      }
      do {
        let player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: file))
        player.delegate = self
        player.volume = Self.loudness(volume)
        self.player = player
        play()
        result(nil)
      } catch {
        // The same as for one that fails later, which is how the other side hears it.
        state = "failed \((error as NSError).code)"
        result(nil)
      }
    case "pause":
      player?.pause()
      result(nil)
    case "resume":
      if state == "playing" { play() }
      result(nil)
    case "stop":
      stop()
      result(nil)
    case "volume":
      if let volume { player?.volume = Self.loudness(volume) }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func play() {
    state = player?.play() == true ? "playing" : "failed to start"
  }

  private func stop() {
    player?.delegate = nil
    player?.stop()
    player = nil
    state = "stopped"
  }

  private static func loudness(_ volume: Double) -> Float {
    volume.isFinite ? Float(min(max(volume, 0), 1)) : 0
  }

  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    if player === self.player { state = flag ? "ended" : "failed to decode" }
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
    if player === self.player { state = "failed to decode" }
  }
}
