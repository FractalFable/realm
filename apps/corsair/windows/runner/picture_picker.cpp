#include "picture_picker.h"

#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <cstring>
#include <utility>

#include "utils.h"

using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

PicturePicker::PicturePicker(flutter::BinaryMessenger* messenger, HWND owner)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "corsair/pictures",
          &flutter::StandardMethodCodec::GetInstance())),
      owner_(owner) {
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "paste") {
      std::vector<uint8_t> file;
      if (!Paste(owner_, &file)) {
        result->Error("not_pasted", std::to_string(::GetLastError()));
      } else if (file.empty()) {
        result->Success();
      } else {
        result->Success(EncodableValue(std::move(file)));
      }
      return;
    }
    if (call.method_name() != "pick") {
      result->NotImplemented();
      return;
    }
    // The app goes on while the window is open, and could ask again.
    if (is_open_) {
      result->Success();
      return;
    }
    // Flutter takes all of its waiting tasks at once. This is one of them, and
    // the others, such as the next frame, would wait until the window closes.
    if (::PostMessage(owner_, kOpenMessage, 0, 0)) {
      picking_ = std::move(result);
      is_open_ = true;
    } else {
      result->Error("not_picked", std::to_string(::GetLastError()));
    }
  });
}

PicturePicker::~PicturePicker() { channel_->SetMethodCallHandler(nullptr); }

void PicturePicker::Open() {
  const auto result = std::move(picking_);
  if (!result) {
    return;
  }
  const HWND owner = owner_;
  std::string path;
  const HRESULT status = Pick(owner, &path);
  // The app can end while the window is open. This is deleted then, so nothing
  // of it may be used before this check.
  if (!::IsWindow(owner)) {
    return;
  }
  is_open_ = false;
  if (SUCCEEDED(status)) {
    result->Success(EncodableValue(path));
  } else if (status == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
    result->Success();
  } else {
    result->Error("not_picked", std::to_string(status));
  }
}

HRESULT PicturePicker::Pick(HWND owner, std::string* path) {
  ComPtr<IFileOpenDialog> dialog;
  HRESULT status = ::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                      CLSCTX_INPROC_SERVER,
                                      IID_PPV_ARGS(&dialog));
  if (FAILED(status)) {
    return status;
  }
  const COMDLG_FILTERSPEC kinds[] = {
      {L"Pictures", L"*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp"}};
  FILEOPENDIALOGOPTIONS options = 0;
  status = dialog->SetFileTypes(ARRAYSIZE(kinds), kinds);
  if (SUCCEEDED(status)) {
    status = dialog->SetTitle(L"Choose a picture");
  }
  if (SUCCEEDED(status)) {
    status = dialog->GetOptions(&options);
  }
  if (SUCCEEDED(status)) {
    status = dialog->SetOptions(options | FOS_FORCEFILESYSTEM |
                                FOS_FILEMUSTEXIST | FOS_NOCHANGEDIR);
  }
  if (SUCCEEDED(status)) {
    status = dialog->Show(owner);
  }
  ComPtr<IShellItem> file;
  if (SUCCEEDED(status)) {
    status = dialog->GetResult(&file);
  }
  PWSTR name = nullptr;
  if (SUCCEEDED(status)) {
    status = file->GetDisplayName(SIGDN_FILESYSPATH, &name);
  }
  if (SUCCEEDED(status)) {
    *path = Utf8FromUtf16(name);
    ::CoTaskMemFree(name);
  }
  return status;
}

bool PicturePicker::Paste(HWND owner, std::vector<uint8_t>* file) {
  if (!::IsClipboardFormatAvailable(CF_DIB)) {
    return true;
  }
  if (!::OpenClipboard(owner)) {
    return false;
  }
  // Windows makes this out of every kind of copied picture. It is a BMP file
  // without the head.
  const HANDLE handle = ::GetClipboardData(CF_DIB);
  const void* data = handle ? ::GlobalLock(handle) : nullptr;
  if (data) {
    const SIZE_T size = ::GlobalSize(handle);
    BITMAPINFOHEADER info = {};
    if (size > sizeof(info)) {
      std::memcpy(&info, data, sizeof(info));
      SIZE_T offset = info.biSize;
      if (info.biSize == sizeof(info) && info.biCompression == BI_BITFIELDS) {
        offset += 3 * sizeof(DWORD);
      }
      if (info.biClrUsed > 0 && info.biClrUsed <= 256) {
        offset += info.biClrUsed * sizeof(RGBQUAD);
      } else if (info.biClrUsed == 0 && info.biBitCount <= 8) {
        offset += (SIZE_T{1} << info.biBitCount) * sizeof(RGBQUAD);
      }
      if (offset < size) {
        BITMAPFILEHEADER head = {};
        head.bfType = 0x4D42;  // BM
        head.bfSize = static_cast<DWORD>(sizeof(head) + size);
        head.bfOffBits = static_cast<DWORD>(sizeof(head) + offset);
        file->resize(sizeof(head) + size);
        std::memcpy(file->data(), &head, sizeof(head));
        std::memcpy(file->data() + sizeof(head), data, size);
      }
    }
    ::GlobalUnlock(handle);
  }
  ::CloseClipboard();
  return true;
}
