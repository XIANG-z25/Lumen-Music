#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

// Enforces a single desktop application instance via a named Win32 mutex and
// activates an already-running primary FlutterWindow when relaunched.
class SingleInstance {
 public:
  SingleInstance() = default;
  ~SingleInstance() { Release(); }

  SingleInstance(const SingleInstance&) = delete;
  SingleInstance& operator=(const SingleInstance&) = delete;

  // Attempts to acquire the user-session single-instance lock.
  // Returns true if this process is the primary instance; returns false if
  // another instance is already active.
  bool AcquireLock() {
    Release();
    mutex_ = ::CreateMutexW(nullptr, FALSE, kMutexName);
    const DWORD err = ::GetLastError();
    if (mutex_ == nullptr) {
      return err != ERROR_ACCESS_DENIED;
    }
    if (err == ERROR_ALREADY_EXISTS) {
      Release();
      return false;
    }
    active_instance_ = this;
    return true;
  }

  void Release() {
    if (active_instance_ == this) {
      active_instance_ = nullptr;
    }
    if (mutex_ != nullptr) {
      ::CloseHandle(mutex_);
      mutex_ = nullptr;
    }
  }

  static void ReleaseActiveLock() {
    if (active_instance_ != nullptr) {
      active_instance_->Release();
    }
  }

  // Locates the primary instance's top-level window and asks it to restore and
  // move to the foreground. Polls briefly in case the primary instance is
  // still completing window creation.
  static bool ActivateExistingWindow() {
    const UINT activate_msg = GetActivateMessageId();
    for (int attempt = 0; attempt < 30; ++attempt) {
      const HWND existing = FindExistingWindow();
      if (existing != nullptr) {
        DWORD pid = 0;
        ::GetWindowThreadProcessId(existing, &pid);
        if (pid != 0) {
          ::AllowSetForegroundWindow(pid);
        }
        DWORD_PTR msg_result = 0;
        if (::SendMessageTimeoutW(existing, activate_msg, 0, 0,
                                  SMTO_ABORTIFHUNG | SMTO_BLOCK, 1500,
                                  &msg_result) != 0) {
          return true;
        }
        ::PostMessageW(existing, activate_msg, 0, 0);
        return true;
      }
      ::Sleep(50);
    }
    return false;
  }

  static UINT GetActivateMessageId() {
    static const UINT msg_id = ::RegisterWindowMessageW(kActivateMessageName);
    return msg_id;
  }

  static void TagWindow(HWND hwnd) {
    if (!hwnd || !::IsWindow(hwnd)) {
      return;
    }
    ::SetPropW(hwnd, kWindowPropName, reinterpret_cast<HANDLE>(1));
    const UINT msg = GetActivateMessageId();
    if (msg != 0) {
      ::ChangeWindowMessageFilterEx(hwnd, msg, MSGFLT_ALLOW, nullptr);
    }
  }

  static void UntagWindow(HWND hwnd) {
    if (hwnd) {
      ::RemovePropW(hwnd, kWindowPropName);
    }
  }

 private:
  static constexpr const wchar_t kMutexName[] =
      L"Local\\LumenMusic_SingleInstance_Mutex_v1";
  static constexpr const wchar_t kWindowPropName[] =
      L"LumenMusic_MainWindow_Prop_v1";
  static constexpr const wchar_t kActivateMessageName[] =
      L"LumenMusic_ActivateExistingWindow_Msg_v1";

  static BOOL CALLBACK EnumWindowProc(HWND hwnd, LPARAM lparam) {
    if (::IsWindow(hwnd) && ::GetPropW(hwnd, kWindowPropName) != nullptr) {
      *reinterpret_cast<HWND*>(lparam) = hwnd;
      return FALSE;
    }
    return TRUE;
  }

  static HWND FindExistingWindow() {
    HWND found = nullptr;
    ::EnumWindows(&EnumWindowProc, reinterpret_cast<LPARAM>(&found));
    return found;
  }

  HANDLE mutex_ = nullptr;
  static inline SingleInstance* active_instance_ = nullptr;
};

#endif  // RUNNER_SINGLE_INSTANCE_H_
