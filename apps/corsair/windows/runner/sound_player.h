#ifndef RUNNER_SOUND_PLAYER_H_
#define RUNNER_SOUND_PLAYER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <wrl/client.h>
#include <xaudio2.h>

#include <atomic>
#include <cstdint>
#include <map>
#include <memory>
#include <string>
#include <vector>

// Plays the short sounds of the game, many at the same time and without delay.
//
// The other side is WindowsSoundOutput in packages/corsair_table. This is part
// of the app and no plugin, because Windows lets only administrators and
// developers build an app that has plugins.
class SoundPlayer {
 public:
  explicit SoundPlayer(flutter::BinaryMessenger* messenger);
  ~SoundPlayer();

  SoundPlayer(const SoundPlayer&) = delete;
  SoundPlayer& operator=(const SoundPlayer&) = delete;

 private:
  struct Sound {
    WAVEFORMATEX format = {};
    std::vector<BYTE> samples;
  };

  // Hears when the engine breaks. It calls from a thread of its own.
  struct Breakdown : public IXAudio2EngineCallback {
    void STDMETHODCALLTYPE OnProcessingPassStart() override {}
    void STDMETHODCALLTYPE OnProcessingPassEnd() override {}
    void STDMETHODCALLTYPE OnCriticalError(HRESULT) override {
      happened = true;
    }
    std::atomic<bool> happened{false};
  };

  // Decodes the MP3 |file|. Leaves |sound| without samples if it cannot.
  static HRESULT Decode(const std::vector<uint8_t>& file, Sound* sound);

  // Opens the speakers, unless they are open.
  bool Open();
  void Close();

  // Forgets the voices that have ended, or |all|.
  void DropVoices(bool all);

  HRESULT Play(const Sound& sound, float volume, float pitch);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool can_decode_ = false;

  // The voices play from the samples in here, so nothing in it ever changes.
  std::map<std::string, Sound> sounds_;

  Breakdown breakdown_;
  Microsoft::WRL::ComPtr<IXAudio2> engine_;
  IXAudio2MasteringVoice* speakers_ = nullptr;
  std::vector<IXAudio2SourceVoice*> voices_;
};

#endif  // RUNNER_SOUND_PLAYER_H_
