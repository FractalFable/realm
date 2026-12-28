#ifndef RUNNER_PICTURE_PICKER_H_
#define RUNNER_PICTURE_PICKER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

// Asks the player for a picture with the window for files of Windows.
//
// The other side is pickPicture in packages/corsair_table. This is part of the
// app and no plugin, for the same reason as SoundPlayer.
class PicturePicker {
 public:
  // |owner| gets no clicks while the window is open.
  PicturePicker(flutter::BinaryMessenger* messenger, HWND owner);
  ~PicturePicker();

  PicturePicker(const PicturePicker&) = delete;
  PicturePicker& operator=(const PicturePicker&) = delete;

 private:
  // Puts the path of the chosen file into |path|. Gives
  // HRESULT_FROM_WIN32(ERROR_CANCELLED) if the player chooses none.
  static HRESULT Pick(HWND owner, std::string* path);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool is_open_ = false;
};

#endif  // RUNNER_PICTURE_PICKER_H_
