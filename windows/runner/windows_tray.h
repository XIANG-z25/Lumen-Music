#ifndef RUNNER_WINDOWS_TRAY_H_
#define RUNNER_WINDOWS_TRAY_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

// Manages the Windows notification area (system tray) icon, context menu,
// and close-to-tray lifecycle directly on the main FlutterWindow HWND.
class WindowsTray {
 public:
  WindowsTray() = default;
  ~WindowsTray();

  WindowsTray(const WindowsTray&) = delete;
  WindowsTray& operator=(const WindowsTray&) = delete;

  // Attaches the tray icon and MethodChannel ("com.lumenmusic/tray") to
  // the top-level FlutterWindow HWND.
  void Initialize(HWND hwnd, flutter::BinaryMessenger* messenger);

  // Unregisters the MethodChannel handler, deletes the tray icon, and releases
  // Win32 icon resources.
  void Dispose();

  // Processes tray callbacks, TaskbarCreated broadcasts, DPI changes, and
  // close/exit messages. Returns true if the message was completely handled.
  bool HandleMessage(HWND hwnd,
                     UINT message,
                     WPARAM wparam,
                     LPARAM lparam,
                     LRESULT* result);

  void SetCloseBehavior(bool minimize_to_tray) {
    minimize_to_tray_ = minimize_to_tray;
  }

  bool HideToTray(bool show_balloon);
  void ShowMainWindow();
  void RequestExit();

 private:
  void LoadTrayIcon();
  void FreeTrayIcon();
  bool EnsureAdded(const char* reason);
  void UpdateTooltip();
  void ShowContextMenu();
  void NotifyDartAction(const std::string& action);
  void LogTray(const std::string& line) const;
  [[noreturn]] void ExitAppProcess(HWND hwnd, const char* reason);

  HWND hwnd_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  HICON tray_icon_ = nullptr;
  bool owns_tray_icon_ = false;
  UINT taskbar_created_msg_ = 0;

  bool added_ = false;
  bool minimize_to_tray_ = true;
  bool exiting_ = false;
  bool menu_open_ = false;
  bool shown_balloon_once_ = false;
  int retry_count_ = 0;

  std::wstring tooltip_ = L"Lumen Music \u2014 \u7f51\u6613\u4e91\u5ba2\u6237\u7aef";
  std::wstring song_title_;
  bool is_playing_ = false;
  bool desktop_lyrics_visible_ = false;
  bool desktop_lyrics_locked_ = false;
};

#endif  // RUNNER_WINDOWS_TRAY_H_
