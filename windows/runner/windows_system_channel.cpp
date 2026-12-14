#include "windows_system_channel.h"

// windows.h must precede shobjidl.h and shellapi.h.
#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "utils.h"

namespace {

std::wstring Utf16FromUtf8Local(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int required = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (required <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(required), L'\0');
  const int converted = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(),
      required);
  if (converted <= 0) {
    return std::wstring();
  }
  return wide;
}

}  // namespace

WindowsSystemChannel::~WindowsSystemChannel() {
  Dispose();
}

void WindowsSystemChannel::Initialize(HWND hwnd,
                                      flutter::BinaryMessenger* messenger) {
  hwnd_ = hwnd;
  if (!messenger) {
    return;
  }
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.lumenmusic/system",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
        if (call.method_name() == "pickFolder") {
          std::string title;
          if (args) {
            const auto it = args->find(flutter::EncodableValue("title"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<std::string>(&it->second)) {
                title = *val;
              }
            }
          }
          const std::string picked = PickFolder(title);
          if (picked.empty()) {
            result->Success(flutter::EncodableValue());
          } else {
            result->Success(flutter::EncodableValue(picked));
          }
          return;
        }

        if (call.method_name() == "revealFile") {
          std::string path;
          if (args) {
            const auto it = args->find(flutter::EncodableValue("path"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<std::string>(&it->second)) {
                path = *val;
              }
            }
          }
          result->Success(flutter::EncodableValue(RevealFile(path)));
          return;
        }

        if (call.method_name() == "openUrl") {
          std::string url;
          if (args) {
            const auto it = args->find(flutter::EncodableValue("url"));
            if (it != args->end()) {
              if (const auto* val = std::get_if<std::string>(&it->second)) {
                url = *val;
              }
            }
          }
          result->Success(flutter::EncodableValue(OpenUrl(url)));
          return;
        }

        result->NotImplemented();
      });
}

void WindowsSystemChannel::Dispose() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  hwnd_ = nullptr;
}

std::string WindowsSystemChannel::PickFolder(const std::string& title) const {
  IFileOpenDialog* dialog = nullptr;
  const HRESULT hr = ::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                        CLSCTX_INPROC_SERVER,
                                        IID_PPV_ARGS(&dialog));
  if (FAILED(hr) || !dialog) {
    return std::string();
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
                       FOS_PATHMUSTEXIST);
  }
  if (!title.empty()) {
    const std::wstring wtitle = Utf16FromUtf8Local(title);
    if (!wtitle.empty()) {
      dialog->SetTitle(wtitle.c_str());
    }
  }

  std::string selected;
  if (SUCCEEDED(dialog->Show(hwnd_))) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dialog->GetResult(&item)) && item) {
      PWSTR file_path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &file_path)) &&
          file_path) {
        selected = Utf8FromUtf16(file_path);
        ::CoTaskMemFree(file_path);
      }
      item->Release();
    }
  }

  dialog->Release();
  return selected;
}

bool WindowsSystemChannel::RevealFile(const std::string& path) const {
  if (path.empty()) {
    return false;
  }
  const std::wstring wpath = Utf16FromUtf8Local(path);
  if (wpath.empty()) {
    return false;
  }
  const std::wstring params = L"/select,\"" + wpath + L"\"";
  const HINSTANCE res = ::ShellExecuteW(
      hwnd_, L"open", L"explorer.exe", params.c_str(), nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<intptr_t>(res) > 32;
}

bool WindowsSystemChannel::OpenUrl(const std::string& url) const {
  if (url.rfind("https://", 0) != 0 && url.rfind("http://", 0) != 0) {
    return false;
  }
  const std::wstring wurl = Utf16FromUtf8Local(url);
  if (wurl.empty()) {
    return false;
  }
  const HINSTANCE res = ::ShellExecuteW(
      hwnd_, L"open", wurl.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<intptr_t>(res) > 32;
}
