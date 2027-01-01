#ifndef RUNNER_PICTURE_PICKER_H_
#define RUNNER_PICTURE_PICKER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

// Asks the player for a picture with the window for files of Windows, and gets
// the one that they have copied.
//
// The other sides are pickPicture in packages/corsair_table and
// listenForPictures in packages/corsair_scan. This is part of the
// app and no plugin, for the same reason as SoundPlayer.
class PicturePicker {
 public:
  // |owner| gets this message when it is time to call |Open|.
  static constexpr UINT kOpenMessage = WM_APP + 1;

  // |owner| gets no clicks while the window is open.
  PicturePicker(flutter::BinaryMessenger* messenger, HWND owner);
  ~PicturePicker();

  PicturePicker(const PicturePicker&) = delete;
  PicturePicker& operator=(const PicturePicker&) = delete;

  // Opens the window that the app has asked for, and answers when it closes.
  void Open();

 private:
  // Puts the path of the chosen file into |path|. Gives
  // HRESULT_FROM_WIN32(ERROR_CANCELLED) if the player chooses none.
  static HRESULT Pick(HWND owner, std::string* path);

  // Puts the copied picture into |file| as a BMP file. Leaves it empty if
  // something else was copied. Gives false if another program is using the
  // clipboard.
  static bool Paste(HWND owner, std::vector<uint8_t>* file);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  HWND owner_;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> picking_;
  bool is_open_ = false;
};

#endif  // RUNNER_PICTURE_PICKER_H_
