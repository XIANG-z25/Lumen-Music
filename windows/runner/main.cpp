#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "single_instance.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  SingleInstance single_instance;
  if (!single_instance.AcquireLock()) {
    if (!SingleInstance::ActivateExistingWindow() &&
        !single_instance.AcquireLock()) {
      ::MessageBoxW(
          nullptr,
          L"\u68c0\u6d4b\u5230\u540e\u53f0\u5df2\u6709 Lumen Music \u8fdb\u7a0b\u672a\u6b63\u5e38\u54cd\u5e94\u7a97\u53e3\uff0c\u8bf7\u5728\u4efb\u52a1\u7ba1\u7406\u5668\u4e2d\u7ed3\u675f lumen_music.exe \u540e\u91cd\u8bd5\u3002",
          L"Lumen Music",
          MB_OK | MB_ICONWARNING | MB_SETFOREGROUND);
    }
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Lumen Music", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  single_instance.Release();
  ::CoUninitialize();
  TerminateCurrentProcessWithWatchdog(EXIT_SUCCESS, 350);
}
