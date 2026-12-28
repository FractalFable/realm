#include "window_controls.h"

#include <flutter/standard_method_codec.h>

#include <variant>

using flutter::EncodableValue;

WindowControls::WindowControls(flutter::BinaryMessenger* messenger,
                               HWND window)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "corsair/window",
          &flutter::StandardMethodCodec::GetInstance())),
      window_(window) {
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "setFullscreen") {
      const auto* wanted = std::get_if<bool>(call.arguments());
      if (wanted && SetFullscreen(*wanted)) {
        result->Success();
      } else {
        result->Error("not_changed");
      }
    } else if (call.method_name() == "close") {
      // As with the button of the window, so the app can still ask.
      ::PostMessage(window_, WM_CLOSE, 0, 0);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

WindowControls::~WindowControls() {
  channel_->SetMethodCallHandler(nullptr);
}

bool WindowControls::SetFullscreen(bool is_fullscreen) {
  if (is_fullscreen == is_fullscreen_) {
    return true;
  }
  const LONG_PTR style = ::GetWindowLongPtr(window_, GWL_STYLE);
  if (is_fullscreen) {
    if (!::GetWindowPlacement(window_, &placement_)) {
      return false;
    }
    is_fullscreen_ = true;
    // Without WS_MAXIMIZE, or it would not get maximized again afterwards.
    ::SetWindowLongPtr(window_, GWL_STYLE,
                       style & ~(WS_OVERLAPPEDWINDOW | WS_MAXIMIZE));
    if (Fill(::MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST))) {
      return true;
    }
    ::SetWindowLongPtr(window_, GWL_STYLE, style);
    is_fullscreen_ = false;
    return false;
  }
  is_fullscreen_ = false;
  ::SetWindowLongPtr(window_, GWL_STYLE, style | WS_OVERLAPPEDWINDOW);
  ::SetWindowPlacement(window_, &placement_);
  ::SetWindowPos(window_, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                     SWP_FRAMECHANGED);
  return true;
}

bool WindowControls::Fill(HMONITOR monitor) {
  MONITORINFO info = {sizeof(MONITORINFO)};
  if (!::GetMonitorInfo(monitor, &info)) {
    return false;
  }
  const RECT& screen = info.rcMonitor;
  return ::SetWindowPos(window_, nullptr, screen.left, screen.top,
                        screen.right - screen.left, screen.bottom - screen.top,
                        SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE |
                            SWP_FRAMECHANGED) != 0;
}

void WindowControls::Refill() {
  RECT now;
  MONITORINFO info = {sizeof(MONITORINFO)};
  const HMONITOR monitor =
      ::MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST);
  if (is_fullscreen_ && !::IsIconic(window_) &&
      ::GetWindowRect(window_, &now) && ::GetMonitorInfo(monitor, &info) &&
      !::EqualRect(&now, &info.rcMonitor)) {
    Fill(monitor);
  }
}
