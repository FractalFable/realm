#ifndef RUNNER_WINDOW_CONTROLS_H_
#define RUNNER_WINDOW_CONTROLS_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Lets the app fill the whole screen, and close its window.
//
// The other side is AppWindow in lib/src/app_window.dart. This is part of the
// app and no plugin, for the same reason as SoundPlayer.
class WindowControls {
 public:
  WindowControls(flutter::BinaryMessenger* messenger, HWND window);
  ~WindowControls();

  WindowControls(const WindowControls&) = delete;
  WindowControls& operator=(const WindowControls&) = delete;

  bool is_fullscreen() const { return is_fullscreen_; }

  // Fills |monitor|.
  bool Fill(HMONITOR monitor);

  // Fills the screen again if it has another size now. A minimized window waits
  // until it comes back.
  void Refill();

 private:
  bool SetFullscreen(bool is_fullscreen);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  HWND window_;
  bool is_fullscreen_ = false;

  // Where the window was before, and whether it was maximized.
  WINDOWPLACEMENT placement_ = {sizeof(WINDOWPLACEMENT)};
};

#endif  // RUNNER_WINDOW_CONTROLS_H_
