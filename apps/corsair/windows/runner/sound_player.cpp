#include "sound_player.h"

#include <flutter/standard_method_codec.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <shlwapi.h>

#include <algorithm>
#include <cmath>
#include <utility>
#include <variant>

using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

// The value of |key| in |arguments|, or nullptr.
template <typename T>
const T* Find(const EncodableValue* arguments, const char* key) {
  const auto* map = arguments ? std::get_if<EncodableMap>(arguments) : nullptr;
  if (!map) {
    return nullptr;
  }
  const auto entry = map->find(EncodableValue(key));
  return entry == map->end() ? nullptr : std::get_if<T>(&entry->second);
}

}  // namespace

SoundPlayer::SoundPlayer(flutter::BinaryMessenger* messenger)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "corsair/sounds",
          &flutter::StandardMethodCodec::GetInstance())) {
  // Some editions of Windows come without these. They are linked with
  // /DELAYLOAD, so the app starts there, too, but without sounds.
  can_decode_ = ::LoadLibraryExW(L"mfplat.dll", nullptr,
                                 LOAD_LIBRARY_SEARCH_SYSTEM32) &&
                ::LoadLibraryExW(L"mfreadwrite.dll", nullptr,
                                 LOAD_LIBRARY_SEARCH_SYSTEM32) &&
                SUCCEEDED(::MFStartup(MF_VERSION, MFSTARTUP_LITE));

  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto* name = Find<std::string>(call.arguments(), "name");
    if (call.method_name() == "stop") {
      DropVoices(true);
      result->Success();
    } else if (call.method_name() == "load" && name) {
      const auto* file = Find<std::vector<uint8_t>>(call.arguments(), "file");
      HRESULT status = can_decode_ && file ? S_OK : E_FAIL;
      if (SUCCEEDED(status) && sounds_.count(*name) == 0) {
        Sound sound;
        status = Decode(*file, &sound);
        if (SUCCEEDED(status)) {
          sounds_.emplace(*name, std::move(sound));
        }
      }
      if (FAILED(status)) {
        result->Error("not_decoded", std::to_string(status));
        return;
      }
      // Now, because it takes a moment.
      Open();
      const Sound& sound = sounds_.at(*name);
      result->Success(EncodableValue(static_cast<int32_t>(
          sound.samples.size() * 1000 / sound.format.nAvgBytesPerSec)));
    } else if (call.method_name() == "play" && name) {
      const auto* volume = Find<double>(call.arguments(), "volume");
      const auto* pitch = Find<double>(call.arguments(), "pitch");
      const auto sound = sounds_.find(*name);
      if (volume && sound != sounds_.end()) {
        const HRESULT status =
            Play(sound->second, static_cast<float>(*volume),
                 pitch ? static_cast<float>(*pitch) : 1.0f);
        if (FAILED(status)) {
          // Next time, it tries with the speakers that are there then.
          Close();
          result->Error("not_played", std::to_string(status));
          return;
        }
      }
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

SoundPlayer::~SoundPlayer() {
  channel_->SetMethodCallHandler(nullptr);
  Close();
  if (can_decode_) {
    ::MFShutdown();
  }
}

HRESULT SoundPlayer::Decode(const std::vector<uint8_t>& file, Sound* sound) {
  ComPtr<IStream> memory;
  memory.Attach(
      ::SHCreateMemStream(file.data(), static_cast<UINT>(file.size())));
  if (!memory) {
    return E_OUTOFMEMORY;
  }
  ComPtr<IMFByteStream> bytes;
  HRESULT status = ::MFCreateMFByteStreamOnStream(memory.Get(), &bytes);
  if (FAILED(status)) {
    return status;
  }
  // There is no name of a file that would say what it is.
  ComPtr<IMFAttributes> about;
  if (SUCCEEDED(bytes.As(&about))) {
    about->SetString(MF_BYTESTREAM_CONTENT_TYPE, L"audio/mpeg");
  }
  ComPtr<IMFSourceReader> reader;
  status = ::MFCreateSourceReaderFromByteStream(bytes.Get(), nullptr, &reader);
  if (FAILED(status)) {
    return status;
  }

  constexpr DWORD kAudio =
      static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
  ComPtr<IMFMediaType> wanted;
  status = ::MFCreateMediaType(&wanted);
  if (SUCCEEDED(status)) {
    status = wanted->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  }
  if (SUCCEEDED(status)) {
    status = wanted->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
  }
  if (SUCCEEDED(status)) {
    status = wanted->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  }
  if (SUCCEEDED(status)) {
    status = reader->SetCurrentMediaType(kAudio, nullptr, wanted.Get());
  }
  ComPtr<IMFMediaType> actual;
  if (SUCCEEDED(status)) {
    status = reader->GetCurrentMediaType(kAudio, &actual);
  }
  if (FAILED(status)) {
    return status;
  }
  sound->format.wFormatTag = WAVE_FORMAT_PCM;
  sound->format.wBitsPerSample = 16;
  sound->format.nChannels = static_cast<WORD>(
      ::MFGetAttributeUINT32(actual.Get(), MF_MT_AUDIO_NUM_CHANNELS, 0));
  sound->format.nSamplesPerSec =
      ::MFGetAttributeUINT32(actual.Get(), MF_MT_AUDIO_SAMPLES_PER_SECOND, 0);
  sound->format.nBlockAlign = sound->format.nChannels * 2;
  sound->format.nAvgBytesPerSec =
      sound->format.nSamplesPerSec * sound->format.nBlockAlign;
  if (sound->format.nAvgBytesPerSec == 0) {
    return E_FAIL;
  }

  while (true) {
    DWORD flags = 0;
    ComPtr<IMFSample> sample;
    status =
        reader->ReadSample(kAudio, 0, nullptr, &flags, nullptr, &sample);
    if (FAILED(status)) {
      return status;
    }
    if (sample) {
      ComPtr<IMFMediaBuffer> buffer;
      BYTE* data = nullptr;
      DWORD length = 0;
      status = sample->ConvertToContiguousBuffer(&buffer);
      if (SUCCEEDED(status)) {
        status = buffer->Lock(&data, nullptr, &length);
      }
      if (FAILED(status)) {
        return status;
      }
      sound->samples.insert(sound->samples.end(), data, data + length);
      buffer->Unlock();
    }
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) {
      return sound->samples.empty() ? E_FAIL : S_OK;
    }
  }
}

bool SoundPlayer::Open() {
  if (breakdown_.happened) {
    Close();
    breakdown_.happened = false;
  }
  if (speakers_) {
    return true;
  }
  if (FAILED(::XAudio2Create(&engine_)) ||
      FAILED(engine_->RegisterForCallbacks(&breakdown_)) ||
      FAILED(engine_->CreateMasteringVoice(&speakers_))) {
    Close();
    return false;
  }
  return true;
}

void SoundPlayer::Close() {
  DropVoices(true);
  if (speakers_) {
    speakers_->DestroyVoice();
    speakers_ = nullptr;
  }
  engine_.Reset();
}

void SoundPlayer::DropVoices(bool all) {
  const auto ended = std::remove_if(
      voices_.begin(), voices_.end(), [all](IXAudio2SourceVoice* voice) {
        XAUDIO2_VOICE_STATE state = {};
        voice->GetState(&state, XAUDIO2_VOICE_NOSAMPLESPLAYED);
        if (!all && state.BuffersQueued > 0) {
          return false;
        }
        voice->DestroyVoice();
        return true;
      });
  voices_.erase(ended, voices_.end());
}

HRESULT SoundPlayer::Play(const Sound& sound, float volume, float pitch) {
  if (!Open()) {
    return E_FAIL;
  }
  DropVoices(false);
  IXAudio2SourceVoice* voice = nullptr;
  HRESULT status = engine_->CreateSourceVoice(
      &voice, &sound.format, 0, XAUDIO2_DEFAULT_FREQ_RATIO);
  if (FAILED(status)) {
    return status;
  }
  voices_.push_back(voice);
  XAUDIO2_BUFFER buffer = {};
  buffer.Flags = XAUDIO2_END_OF_STREAM;
  buffer.AudioBytes = static_cast<UINT32>(sound.samples.size());
  buffer.pAudioData = sound.samples.data();
  status = voice->SetVolume(volume);
  if (SUCCEEDED(status)) {
    // Up to an octave higher, which is the most this voice was made for.
    status = voice->SetFrequencyRatio(
        std::isfinite(pitch)
            ? std::clamp(pitch, 1.0f, XAUDIO2_DEFAULT_FREQ_RATIO)
            : 1.0f);
  }
  if (SUCCEEDED(status)) {
    status = voice->SubmitSourceBuffer(&buffer);
  }
  return SUCCEEDED(status) ? voice->Start() : status;
}
