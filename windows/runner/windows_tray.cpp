#include "windows_tray.h"

// windows.h must precede shellapi.h.
#include <windows.h>
#include <shellapi.h>

#include <cstring>
#include <fstream>
#include <iomanip>
#include <sstream>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "resource.h"
#include "single_instance.h"
#include "utils.h"

namespace {

constexpr UINT kWmTrayCallback = WM_APP + 101;
constexpr UINT kWmTrayExitApp = WM_APP + 102;
constexpr UINT kTrayIconId = 1001;
constexpr UINT_PTR kTrayRetryTimerId = 9001;
constexpr UINT_PTR kExitTimeoutTimerId = 9002;
constexpr int kMaxAddRetries = 5;

constexpr UINT kCmdPlayPause = 2001;
constexpr UINT kCmdPrev = 2002;
constexpr UINT kCmdNext = 2003;
constexpr UINT kCmdShowWindow = 2004;
constexpr UINT kCmdExitApp = 2005;
constexpr UINT kCmdToggleDesktopLyrics = 2006;
constexpr UINT kCmdToggleLyricsLock = 2007;

std::wstring Utf16FromUtf8(const std::string& utf8) {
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

std::string GetStringArg(const flutter::EncodableMap* args, const char* key) {
  if (!args) {
    return std::string();
  }
  const auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) {
    return std::string();
  }
  if (const auto* val = std::get_if<std::string>(&it->second)) {
    return *val;
  }
  return std::string();
}

bool GetBoolArg(const flutter::EncodableMap* args,
                const char* key,
                bool fallback) {
  if (!args) {
    return fallback;
  }
  const auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) {
    return fallback;
  }
  if (const auto* val = std::get_if<bool>(&it->second)) {
    return *val;
  }
  return fallback;
}

}  // namespace

WindowsTray::~WindowsTray() {
  Dispose();
}

void WindowsTray::Initialize(HWND hwnd, flutter::BinaryMessenger* messenger) {
  hwnd_ = hwnd;
  taskbar_created_msg_ = ::RegisterWindowMessageW(L"TaskbarCreated");
  if (hwnd_ && taskbar_created_msg_ != 0) {
    ::ChangeWindowMessageFilterEx(hwnd_, taskbar_created_msg_, MSGFLT_ALLOW,
                                  nullptr);
  }

  LoadTrayIcon();

  if (messenger) {
    channel_ =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            messenger, "com.lumenmusic/tray",
            &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) {
          const std::string& method = call.method_name();
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());

          if (method == "updateState") {
            const std::string tip = GetStringArg(args, "tooltip");
            const std::string song = GetStringArg(args, "songTitle");
            is_playing_ = GetBoolArg(args, "isPlaying", false);
            desktop_lyrics_visible_ =
                GetBoolArg(args, "desktopLyricsVisible", false);
            desktop_lyrics_locked_ =
                GetBoolArg(args, "desktopLyricsLocked", false);
            if (!tip.empty()) {
              tooltip_ = Utf16FromUtf8(tip);
            }
            song_title_ = Utf16FromUtf8(song);
            if (!added_) {
              EnsureAdded("updateState");
            } else {
              UpdateTooltip();
            }
            result->Success(flutter::EncodableValue(added_));
            return;
          }

          if (method == "setCloseBehavior") {
            minimize_to_tray_ = GetBoolArg(args, "minimizeToTray", true);
            result->Success(flutter::EncodableValue(true));
            return;
          }

          if (method == "hideToTray") {
            const bool show_balloon = GetBoolArg(args, "showBalloon", false);
            const bool ok = HideToTray(show_balloon);
            result->Success(flutter::EncodableValue(ok));
            return;
          }

          if (method == "showMainWindow") {
            ShowMainWindow();
            result->Success(flutter::EncodableValue(true));
            return;
          }

          if (method == "exitApp") {
            result->Success(flutter::EncodableValue(true));
            RequestExit();
            return;
          }

          result->NotImplemented();
        });
  }

  if (!EnsureAdded("Initialize") && hwnd_ && ::IsWindow(hwnd_)) {
    retry_count_ = 0;
    ::SetTimer(hwnd_, kTrayRetryTimerId, 1000, nullptr);
  }
}

void WindowsTray::Dispose() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }

  if (hwnd_ && ::IsWindow(hwnd_)) {
    ::KillTimer(hwnd_, kTrayRetryTimerId);
    ::KillTimer(hwnd_, kExitTimeoutTimerId);
  }

  if (added_ && hwnd_) {
    NOTIFYICONDATAW nid = {};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = hwnd_;
    nid.uID = kTrayIconId;
    ::Shell_NotifyIconW(NIM_DELETE, &nid);
    added_ = false;
  }

  FreeTrayIcon();
  hwnd_ = nullptr;
}

bool WindowsTray::HandleMessage(HWND hwnd,
                                UINT message,
                                WPARAM wparam,
                                LPARAM lparam,
                                LRESULT* result) {
  if (message == kWmTrayCallback && wparam == kTrayIconId) {
    const UINT event = static_cast<UINT>(lparam);
    if (event == WM_LBUTTONUP || event == WM_LBUTTONDBLCLK) {
      ShowMainWindow();
    } else if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
      ShowContextMenu();
    }
    *result = 0;
    return true;
  }

  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    added_ = false;
    EnsureAdded("TaskbarCreated");
    *result = 0;
    return true;
  }

  if (message == WM_TIMER && wparam == kTrayRetryTimerId) {
    if (added_ || retry_count_ >= kMaxAddRetries) {
      ::KillTimer(hwnd, kTrayRetryTimerId);
    } else {
      ++retry_count_;
      if (EnsureAdded("TimerRetry")) {
        ::KillTimer(hwnd, kTrayRetryTimerId);
      }
    }
    *result = 0;
    return true;
  }

  if (message == WM_TIMER && wparam == kExitTimeoutTimerId) {
    ExitAppProcess(hwnd,
                   "Exit timeout fallback fired -> terminating process cleanly");
  }

  if (message == kWmTrayExitApp) {
    ExitAppProcess(hwnd, "kWmTrayExitApp terminating process cleanly");
  }

  if (message == WM_CLOSE && !exiting_ && minimize_to_tray_) {
    const bool show_balloon = !shown_balloon_once_;
    shown_balloon_once_ = true;
    HideToTray(show_balloon);
    *result = 0;
    return true;
  }

  if (message == WM_DPICHANGED) {
    LoadTrayIcon();
    if (added_ && hwnd_) {
      NOTIFYICONDATAW nid = {};
      nid.cbSize = sizeof(NOTIFYICONDATAW);
      nid.hWnd = hwnd_;
      nid.uID = kTrayIconId;
      nid.uFlags = NIF_ICON;
      nid.hIcon = tray_icon_;
      ::Shell_NotifyIconW(NIM_MODIFY, &nid);
    }
    // Let Win32Window::MessageHandler handle DPI resize normally.
    return false;
  }

  return false;
}

bool WindowsTray::HideToTray(bool show_balloon) {
  if (!hwnd_ || !::IsWindow(hwnd_)) {
    return false;
  }
  if (!added_) {
    EnsureAdded("HideToTray");
  }
  if (!added_) {
    // Fallback if Explorer tray registration failed: minimize normally rather
    // than stranding an unreachable hidden window.
    LogTray("HideToTray fallback to SW_MINIMIZE because added_ == false");
    ::ShowWindow(hwnd_, SW_MINIMIZE);
    return false;
  }

  if (show_balloon) {
    shown_balloon_once_ = true;
    NOTIFYICONDATAW nid = {};
    nid.cbSize = sizeof(NOTIFYICONDATAW);
    nid.hWnd = hwnd_;
    nid.uID = kTrayIconId;
    nid.uFlags = NIF_INFO;
    nid.dwInfoFlags = NIIF_USER | NIIF_NOSOUND;
    nid.hBalloonIcon = tray_icon_;
    wcsncpy_s(nid.szInfoTitle,
              sizeof(nid.szInfoTitle) / sizeof(nid.szInfoTitle[0]),
              L"Lumen Music", _TRUNCATE);
    wcsncpy_s(
        nid.szInfo, sizeof(nid.szInfo) / sizeof(nid.szInfo[0]),
        L"\u5df2\u6700\u5c0f\u5316\u5230\u53f3\u4e0b\u89d2\u7cfb\u7edf\u6258\u76d8\uff0c\u53f3\u952e\u6258\u76d8\u56fe\u6807\u53ef\u5f7b\u5e95\u9000\u51fa",
        _TRUNCATE);
    ::Shell_NotifyIconW(NIM_MODIFY, &nid);
  }

  ::ShowWindow(hwnd_, SW_HIDE);
  return true;
}

void WindowsTray::ShowMainWindow() {
  if (!hwnd_ || !::IsWindow(hwnd_)) {
    return;
  }
  if (::IsIconic(hwnd_)) {
    ::ShowWindow(hwnd_, SW_RESTORE);
  }
  ::ShowWindow(hwnd_, SW_SHOW);
  ::SetForegroundWindow(hwnd_);
  ::BringWindowToTop(hwnd_);
}

void WindowsTray::RequestExit() {
  exiting_ = true;
  if (hwnd_ && ::IsWindow(hwnd_)) {
    ::PostMessageW(hwnd_, kWmTrayExitApp, 0, 0);
  }
}

void WindowsTray::LoadTrayIcon() {
  FreeTrayIcon();
  const int cx = ::GetSystemMetrics(SM_CXSMICON);
  const int cy = ::GetSystemMetrics(SM_CYSMICON);
  HICON loaded = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      cx, cy, LR_DEFAULTCOLOR));
  if (loaded) {
    tray_icon_ = loaded;
    owns_tray_icon_ = true;
    return;
  }

  loaded = ::LoadIconW(::GetModuleHandleW(nullptr),
                       MAKEINTRESOURCEW(IDI_APP_ICON));
  if (loaded) {
    tray_icon_ = loaded;
    owns_tray_icon_ = false;
    return;
  }

  tray_icon_ = ::LoadIconW(nullptr, IDI_APPLICATION);
  owns_tray_icon_ = false;
}

void WindowsTray::FreeTrayIcon() {
  if (tray_icon_ && owns_tray_icon_) {
    ::DestroyIcon(tray_icon_);
  }
  tray_icon_ = nullptr;
  owns_tray_icon_ = false;
}

bool WindowsTray::EnsureAdded(const char* reason) {
  if (!hwnd_ || !::IsWindow(hwnd_)) {
    LogTray(std::string("EnsureAdded(") + reason + ") skipped: invalid hwnd");
    return false;
  }
  if (!tray_icon_) {
    LoadTrayIcon();
  }

  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kWmTrayCallback;
  nid.hIcon = tray_icon_;
  wcsncpy_s(nid.szTip, sizeof(nid.szTip) / sizeof(nid.szTip[0]),
            tooltip_.c_str(), _TRUNCATE);

  BOOL ok = ::Shell_NotifyIconW(NIM_ADD, &nid);
  DWORD err = ok ? 0 : ::GetLastError();
  if (!ok) {
    // Clean any stale entry for (hWnd, uID) and try once more.
    NOTIFYICONDATAW del = {};
    del.cbSize = sizeof(NOTIFYICONDATAW);
    del.hWnd = hwnd_;
    del.uID = kTrayIconId;
    ::Shell_NotifyIconW(NIM_DELETE, &del);
    ok = ::Shell_NotifyIconW(NIM_ADD, &nid);
    err = ok ? 0 : ::GetLastError();
  }

  added_ = (ok == TRUE);

  NOTIFYICONIDENTIFIER niid = {};
  niid.cbSize = sizeof(NOTIFYICONIDENTIFIER);
  niid.hWnd = hwnd_;
  niid.uID = kTrayIconId;
  RECT rect = {};
  const HRESULT rect_hr = ::Shell_NotifyIconGetRect(&niid, &rect);

  std::ostringstream oss;
  oss << "EnsureAdded(" << reason << ") ok=" << (added_ ? 1 : 0)
      << " err=" << err
      << " hwnd=0x" << std::hex << reinterpret_cast<uintptr_t>(hwnd_)
      << " icon=0x" << reinterpret_cast<uintptr_t>(tray_icon_)
      << " rectHr=0x" << static_cast<unsigned long>(rect_hr)
      << std::dec
      << " rect=(" << rect.left << "," << rect.top << "," << rect.right
      << "," << rect.bottom << ")";
  LogTray(oss.str());
  return added_;
}

void WindowsTray::UpdateTooltip() {
  if (!added_ || !hwnd_) {
    return;
  }
  NOTIFYICONDATAW nid = {};
  nid.cbSize = sizeof(NOTIFYICONDATAW);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_TIP;
  wcsncpy_s(nid.szTip, sizeof(nid.szTip) / sizeof(nid.szTip[0]),
            tooltip_.c_str(), _TRUNCATE);
  ::Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void WindowsTray::ShowContextMenu() {
  if (menu_open_ || !hwnd_ || !::IsWindow(hwnd_)) {
    return;
  }
  HMENU menu = ::CreatePopupMenu();
  if (!menu) {
    return;
  }

  if (!song_title_.empty()) {
    const std::wstring now_playing = L"\u6b63\u5728\u64ad\u653e: " + song_title_;
    ::AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, now_playing.c_str());
  }
  ::AppendMenuW(menu, MF_STRING, kCmdPlayPause,
                is_playing_ ? L"\u6682\u505c" : L"\u64ad\u653e");
  ::AppendMenuW(menu, MF_STRING, kCmdPrev, L"\u4e0a\u4e00\u9996");
  ::AppendMenuW(menu, MF_STRING, kCmdNext, L"\u4e0b\u4e00\u9996");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(
      menu,
      MF_STRING | (desktop_lyrics_visible_ ? MF_CHECKED : MF_UNCHECKED),
      kCmdToggleDesktopLyrics, L"\u684c\u9762\u6b4c\u8bcd");
  if (desktop_lyrics_visible_) {
    ::AppendMenuW(
        menu,
        MF_STRING | (desktop_lyrics_locked_ ? MF_CHECKED : MF_UNCHECKED),
        kCmdToggleLyricsLock,
        desktop_lyrics_locked_ ? L"\u89e3\u9501\u684c\u9762\u6b4c\u8bcd"
                               : L"\u9501\u5b9a\u684c\u9762\u6b4c\u8bcd");
  }
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kCmdShowWindow, L"\u663e\u793a\u4e3b\u754c\u9762");
  ::AppendMenuW(menu, MF_STRING, kCmdExitApp, L"\u9000\u51fa\u5e94\u7528");

  POINT pt = {};
  ::GetCursorPos(&pt);

  menu_open_ = true;
  ::SetForegroundWindow(hwnd_);
  const BOOL raw_cmd = ::TrackPopupMenuEx(
      menu, TPM_LEFTALIGN | TPM_BOTTOMALIGN | TPM_RIGHTBUTTON | TPM_RETURNCMD |
                TPM_NONOTIFY,
      pt.x, pt.y, hwnd_, nullptr);
  ::PostMessageW(hwnd_, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  menu_open_ = false;

  const UINT cmd = static_cast<UINT>(raw_cmd);
  switch (cmd) {
    case kCmdPlayPause:
      NotifyDartAction("play_pause");
      break;
    case kCmdPrev:
      NotifyDartAction("prev");
      break;
    case kCmdNext:
      NotifyDartAction("next");
      break;
    case kCmdToggleDesktopLyrics:
      NotifyDartAction("toggle_desktop_lyrics");
      break;
    case kCmdToggleLyricsLock:
      NotifyDartAction("toggle_lyrics_lock");
      break;
    case kCmdShowWindow:
      ShowMainWindow();
      break;
    case kCmdExitApp:
      exiting_ = true;
      LogTray("Tray context menu exit clicked -> notifying Dart");
      if (hwnd_ && ::IsWindow(hwnd_)) {
        ::SetTimer(hwnd_, kExitTimeoutTimerId, 500, nullptr);
      }
      NotifyDartAction("exit");
      break;
    default:
      break;
  }
}

void WindowsTray::NotifyDartAction(const std::string& action) {
  if (!channel_) {
    return;
  }
  channel_->InvokeMethod(
      "onTrayAction", std::make_unique<flutter::EncodableValue>(action));
}

void WindowsTray::LogTray(const std::string& line) const {
  wchar_t exe_path[MAX_PATH] = {};
  if (::GetModuleFileNameW(nullptr, exe_path, MAX_PATH) == 0) {
    return;
  }
  std::wstring dir_path(exe_path);
  const size_t slash = dir_path.find_last_of(L"\\/");
  if (slash == std::wstring::npos) {
    return;
  }
  dir_path = dir_path.substr(0, slash) + L"\\data";
  ::CreateDirectoryW(dir_path.c_str(), nullptr);

  const std::wstring log_path = dir_path + L"\\tray.log";
  std::ofstream out(log_path, std::ios::app);
  if (!out.is_open()) {
    return;
  }
  SYSTEMTIME st = {};
  ::GetLocalTime(&st);
  out << "[" << st.wYear << "-" << std::setw(2) << std::setfill('0')
      << st.wMonth << "-" << std::setw(2) << std::setfill('0') << st.wDay << " "
      << std::setw(2) << std::setfill('0') << st.wHour << ":" << std::setw(2)
      << std::setfill('0') << st.wMinute << ":" << std::setw(2)
      << std::setfill('0') << st.wSecond << "." << std::setw(3)
      << std::setfill('0') << st.wMilliseconds << "] " << line << "\n";
}

[[noreturn]] void WindowsTray::ExitAppProcess(HWND hwnd, const char* reason) {
  exiting_ = true;
  LogTray(reason);
  Dispose();
  if (hwnd && ::IsWindow(hwnd)) {
    SingleInstance::UntagWindow(hwnd);
    ::ShowWindow(hwnd, SW_HIDE);
  }
  SingleInstance::ReleaseActiveLock();
  TerminateCurrentProcessWithWatchdog(EXIT_SUCCESS, 350);
}
