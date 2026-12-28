#include "picture_picker.h"

#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include "utils.h"

using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

PicturePicker::PicturePicker(flutter::BinaryMessenger* messenger, HWND owner)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "corsair/pictures",
          &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler([this, owner](const auto& call, auto result) {
    if (call.method_name() != "pick") {
      result->NotImplemented();
      return;
    }
    // The app goes on while the window is open, and could ask again.
    if (is_open_) {
      result->Success();
      return;
    }
    is_open_ = true;
    std::string path;
    const HRESULT status = Pick(owner, &path);
    is_open_ = false;
    if (SUCCEEDED(status)) {
      result->Success(EncodableValue(path));
    } else if (status == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
      result->Success();
    } else {
      result->Error("not_picked", std::to_string(status));
    }
  });
}

PicturePicker::~PicturePicker() { channel_->SetMethodCallHandler(nullptr); }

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
