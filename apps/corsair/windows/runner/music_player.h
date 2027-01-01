#ifndef RUNNER_MUSIC_PLAYER_H_
#define RUNNER_MUSIC_PLAYER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <mfmediaengine.h>
#include <wrl/client.h>

#include <memory>
#include <string>

// Plays one long song at a time, straight from its file.
//
// The other side is DeviceMusicOutput in packages/corsair_music. Like
// SoundPlayer, this is part of the app and no plugin.
class MusicPlayer {
 public:
  explicit MusicPlayer(flutter::BinaryMessenger* messenger);
  ~MusicPlayer();

  MusicPlayer(const MusicPlayer&) = delete;
  MusicPlayer& operator=(const MusicPlayer&) = delete;

 private:
  class Listener;

  // Plays the file at |path| from its start, instead of what plays now.
  HRESULT Play(const std::wstring& path, double volume);
  void Stop();

  // "stopped", "playing", "ended", or "failed" with what Windows says.
  std::string State() const;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool can_decode_ = false;

  // Both are new for each song, so that nothing that comes late from one
  // counts for the next.
  Microsoft::WRL::ComPtr<IMFMediaEngine> engine_;
  Microsoft::WRL::ComPtr<Listener> listener_;
};

#endif  // RUNNER_MUSIC_PLAYER_H_
