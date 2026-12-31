import AVFoundation
import FlutterMacOS

/// Plays the sounds of the game. The other side is `sound_output.dart`.
final class SoundPlayer {
  private struct Sound {
    let samples: Data
    let rate: Double
    let channels: Int

    var milliseconds: Int { Int(Double(samples.count / (2 * channels)) * 1000 / rate) }

    /// The sound as a file in memory. One that is played `pitch` times as fast is
    /// as much higher, so only the rate in its head changes.
    func file(pitch: Double) -> Data {
      let rate = UInt32((rate * pitch).rounded())
      let frame = UInt16(2 * channels)
      var file = Data()
      func add<T: FixedWidthInteger>(_ number: T) {
        withUnsafeBytes(of: number.littleEndian) { file.append(contentsOf: $0) }
      }
      file.append(contentsOf: Array("RIFF".utf8))
      add(UInt32(36 + samples.count))
      file.append(contentsOf: Array("WAVEfmt ".utf8))
      add(UInt32(16))
      add(UInt16(1))  // PCM
      add(UInt16(channels))
      add(rate)
      add(rate * UInt32(frame))
      add(frame)
      add(UInt16(16))  // bits
      file.append(contentsOf: Array("data".utf8))
      add(UInt32(samples.count))
      file.append(samples)
      return file
    }
  }

  private let channel: FlutterMethodChannel
  private var sounds: [String: Sound] = [:]
  /// What is heard now. A player that nobody keeps falls silent.
  private var players: [AVAudioPlayer] = []

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "corsair/sounds", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.answer(call, result)
    }
  }

  private func answer(_ call: FlutterMethodCall, _ result: FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    let name = arguments?["name"] as? String
    switch (call.method, name) {
    case ("stop", _):
      players.forEach { $0.stop() }
      players = []
      result(nil)
    case ("load", let name?):
      do {
        if sounds[name] == nil {
          let file = arguments?["file"] as? FlutterStandardTypedData
          sounds[name] = try Self.decode(file?.data ?? Data())
        }
        result(sounds[name]?.milliseconds)
      } catch {
        result(FlutterError(code: "not_decoded", message: "\(error)", details: nil))
      }
    case ("play", let name?):
      // One that is not loaded yet would come too late.
      guard let sound = sounds[name], let volume = arguments?["volume"] as? Double else {
        return result(nil)
      }
      let pitch = arguments?["pitch"] as? Double ?? 1
      players.removeAll { !$0.isPlaying }
      let file = sound.file(pitch: pitch.isFinite ? min(max(pitch, 1), 2) : 1)
      guard let player = try? AVAudioPlayer(data: file) else {
        return result(FlutterError(code: "not_played", message: nil, details: nil))
      }
      player.volume = Float(volume)
      guard player.play() else {
        return result(FlutterError(code: "not_played", message: nil, details: nil))
      }
      players.append(player)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func decode(_ file: Data) throws -> Sound {
    // This reads only from a disk.
    let place = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(UUID().uuidString).mp3")
    try file.write(to: place)
    defer { try? FileManager.default.removeItem(at: place) }
    let audio = try AVAudioFile(forReading: place, commonFormat: .pcmFormatInt16, interleaved: true)
    let format = audio.processingFormat
    let channels = Int(format.channelCount)
    var samples = Data()
    while audio.framePosition < audio.length {
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65536) else { break }
      // The length is a guess for some files, and this fails behind the end.
      do { try audio.read(into: buffer) } catch { break }
      guard buffer.frameLength > 0, let start = buffer.int16ChannelData?[0] else { break }
      let count = Int(buffer.frameLength) * channels
      samples.append(UnsafeBufferPointer(start: start, count: count))
    }
    guard !samples.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
    return Sound(samples: samples, rate: format.sampleRate, channels: channels)
  }
}
