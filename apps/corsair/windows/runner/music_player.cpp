#include "music_player.h"

#include <flutter/standard_method_codec.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <oleauto.h>
#include <wrl/implements.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <variant>

using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ClassicCom;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Make;
using Microsoft::WRL::RuntimeClass;
using Microsoft::WRL::RuntimeClassFlags;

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

std::wstring Utf16FromUtf8(const std::string& text) {
  const int size = static_cast<int>(text.size());
  const int length =
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0);
  std::wstring result(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, result.data(), length);
  return result;
}

double Loudness(double volume) {
  return std::isfinite(volume) ? std::clamp(volume, 0.0, 1.0) : 0.0;
}

}  // namespace

// Hears what happens to one song. Windows calls it from threads of its own.
class MusicPlayer::Listener
    : public RuntimeClass<RuntimeClassFlags<ClassicCom>,
                          IMFMediaEngineNotify> {
 public:
  STDMETHODIMP EventNotify(DWORD event, DWORD_PTR, DWORD status) override {
    if (event == MF_MEDIA_ENGINE_EVENT_ENDED) {
      has_ended = true;
    } else if (event == MF_MEDIA_ENGINE_EVENT_ERROR) {
      error = FAILED(static_cast<HRESULT>(status))
                  ? static_cast<HRESULT>(status)
                  : E_FAIL;
    }
    return S_OK;
  }

  std::atomic<bool> has_ended{false};
  std::atomic<HRESULT> error{S_OK};
};

MusicPlayer::MusicPlayer(flutter::BinaryMessenger* messenger)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "corsair/music",
          &flutter::StandardMethodCodec::GetInstance())) {
  // Some editions of Windows come without it, see SoundPlayer.
  can_decode_ = ::LoadLibraryExW(L"mfplat.dll", nullptr,
                                 LOAD_LIBRARY_SEARCH_SYSTEM32) &&
                SUCCEEDED(::MFStartup(MF_VERSION, MFSTARTUP_LITE));

  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const std::string& method = call.method_name();
    HRESULT status = S_OK;
    if (method == "state") {
      result->Success(EncodableValue(State()));
      return;
    } else if (method == "play") {
      const auto* file = Find<std::string>(call.arguments(), "file");
      const auto* volume = Find<double>(call.arguments(), "volume");
      status = file && volume ? Play(Utf16FromUtf8(*file), *volume)
                              : E_INVALIDARG;
      if (FAILED(status)) {
        Stop();
      }
    } else if (method == "pause") {
      status = engine_ ? engine_->Pause() : S_OK;
    } else if (method == "resume") {
      status = engine_ ? engine_->Play() : S_OK;
    } else if (method == "stop") {
      Stop();
    } else if (method == "volume") {
      const auto* volume = Find<double>(call.arguments(), "volume");
      status = engine_ && volume ? engine_->SetVolume(Loudness(*volume)) : S_OK;
    } else {
      result->NotImplemented();
      return;
    }
    if (FAILED(status)) {
      result->Error("not_played", std::to_string(status));
    } else {
      result->Success();
    }
  });
}

MusicPlayer::~MusicPlayer() {
  channel_->SetMethodCallHandler(nullptr);
  Stop();
  if (can_decode_) {
    ::MFShutdown();
  }
}

HRESULT MusicPlayer::Play(const std::wstring& path, double volume) {
  Stop();
  if (!can_decode_) {
    return E_FAIL;
  }
  ComPtr<IMFMediaEngineClassFactory> factory;
  HRESULT status = ::CoCreateInstance(CLSID_MFMediaEngineClassFactory, nullptr,
                                      CLSCTX_INPROC_SERVER,
                                      IID_PPV_ARGS(&factory));
  ComPtr<IMFAttributes> settings;
  if (SUCCEEDED(status)) {
    status = ::MFCreateAttributes(&settings, 1);
  }
  if (SUCCEEDED(status)) {
    listener_ = Make<Listener>();
    status = listener_ ? settings->SetUnknown(MF_MEDIA_ENGINE_CALLBACK,
                                              listener_.Get())
                       : E_OUTOFMEMORY;
  }
  if (SUCCEEDED(status)) {
    status = factory->CreateInstance(MF_MEDIA_ENGINE_AUDIOONLY, settings.Get(),
                                     &engine_);
  }
  ComPtr<IMFMediaEngineEx> engine;
  if (SUCCEEDED(status)) {
    status = engine_.As(&engine);
  }
  // Opened here and not by its address, in which some letters of a name would
  // mean something else.
  ComPtr<IMFByteStream> bytes;
  if (SUCCEEDED(status)) {
    status = ::MFCreateFile(MF_ACCESSMODE_READ, MF_OPENMODE_FAIL_IF_NOT_EXIST,
                            MF_FILEFLAGS_NONE, path.c_str(), &bytes);
  }
  if (SUCCEEDED(status)) {
    status = engine->SetVolume(Loudness(volume));
  }
  if (SUCCEEDED(status)) {
    // Its ending says what kind of file it is.
    const BSTR name = ::SysAllocString(path.c_str());
    status = name ? engine->SetSourceFromByteStream(bytes.Get(), name)
                  : E_OUTOFMEMORY;
    ::SysFreeString(name);
  }
  return SUCCEEDED(status) ? engine->Play() : status;
}

void MusicPlayer::Stop() {
  if (engine_) {
    engine_->Shutdown();
  }
  engine_.Reset();
  listener_.Reset();
}

std::string MusicPlayer::State() const {
  if (!engine_) {
    return "stopped";
  }
  if (const HRESULT error = listener_->error; FAILED(error)) {
    return "failed " + std::to_string(error);
  }
  return listener_->has_ended ? "ended" : "playing";
}
