#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "music_player.h"
#include "picture_picker.h"
#include "sound_player.h"
#include "win32_window.h"
#include "window_controls.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<SoundPlayer> sound_player_;

  // Plays the music of the app.
  std::unique_ptr<MusicPlayer> music_player_;

  // Asks for a picture of the player.
  std::unique_ptr<PicturePicker> picture_picker_;

  std::unique_ptr<WindowControls> window_controls_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
