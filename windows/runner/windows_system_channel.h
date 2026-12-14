#ifndef RUNNER_WINDOWS_SYSTEM_CHANNEL_H_
#define RUNNER_WINDOWS_SYSTEM_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// Provides native Windows shell dialogs (modern folder picker and Explorer
// file reveal) to Flutter via MethodChannel ("com.lumenmusic/system").
class WindowsSystemChannel {
 public:
  WindowsSystemChannel() = default;
  ~WindowsSystemChannel();

  WindowsSystemChannel(const WindowsSystemChannel&) = delete;
  WindowsSystemChannel& operator=(const WindowsSystemChannel&) = delete;

  void Initialize(HWND hwnd, flutter::BinaryMessenger* messenger);
  void Dispose();

 private:
  std::string PickFolder(const std::string& title) const;
  bool RevealFile(const std::string& path) const;
  bool OpenUrl(const std::string& url) const;

  HWND hwnd_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_WINDOWS_SYSTEM_CHANNEL_H_
