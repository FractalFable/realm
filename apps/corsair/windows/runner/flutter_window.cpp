#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  sound_player_ = std::make_unique<SoundPlayer>(
      flutter_controller_->engine()->messenger());
  music_player_ = std::make_unique<MusicPlayer>(
      flutter_controller_->engine()->messenger());
  picture_picker_ = std::make_unique<PicturePicker>(
      flutter_controller_->engine()->messenger(), GetHandle());
  window_controls_ = std::make_unique<WindowControls>(
      flutter_controller_->engine()->messenger(), GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  window_controls_ = nullptr;
  picture_picker_ = nullptr;
  music_player_ = nullptr;
  sound_player_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;

    // Some programs that bring the window to the front give the keyboard to the
    // window itself, and then the app would get no keys.
    case WM_SETFOCUS:
      if (flutter_controller_ && flutter_controller_->view()) {
        ::SetFocus(flutter_controller_->view()->GetNativeWindow());
        return 0;
      }
      break;

    case PicturePicker::kOpenMessage:
      if (picture_picker_) {
        picture_picker_->Open();
      }
      return 0;

    case WM_DISPLAYCHANGE:
      if (window_controls_) {
        window_controls_->Refill();
      }
      break;
    case WM_SIZE:
      // The screen can have changed while the window was minimized.
      if (window_controls_ && wparam == SIZE_RESTORED) {
        window_controls_->Refill();
      }
      break;
    // The window went to another screen, for example.
    case WM_DPICHANGED:
      if (window_controls_ && window_controls_->is_fullscreen()) {
        window_controls_->Fill(
            ::MonitorFromRect(reinterpret_cast<const RECT*>(lparam),
                              MONITOR_DEFAULTTONEAREST));
        return 0;
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
