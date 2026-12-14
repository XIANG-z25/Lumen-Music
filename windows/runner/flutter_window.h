#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "desktop_lyrics_window.h"
#include "win32_window.h"
#include "windows_system_channel.h"
#include "windows_tray.h"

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

  // Native Win32 system tray controller.
  std::unique_ptr<WindowsTray> tray_;

  // Native Windows shell dialog & Explorer helper channel.
  std::unique_ptr<WindowsSystemChannel> system_channel_;

  // Native Windows always-on-top Desktop Lyrics window.
  std::unique_ptr<DesktopLyricsWindow> desktop_lyrics_;

  // Registered Win32 message used by secondary launches to focus this window.
  UINT activate_message_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
