#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // 同一登录会话只允许一个管理器写配置。
  const wchar_t* title = BlockDockTitle("zh");
  HANDLE instance_lock = CreateMutexW(nullptr, FALSE, L"Local\\BlockDock-1.1-8f120ac1");
  if (instance_lock && GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND previous = nullptr;
    for (const auto* code : {"zh", "ja", "en"}) {
      previous = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", BlockDockTitle(code));
      if (previous) break;
    }
    if (previous) {
      if (IsIconic(previous)) ShowWindow(previous, SW_RESTORE);
      SetForegroundWindow(previous);
    } else {
      MessageBoxW(nullptr, L"请先关闭正在运行的旧版方块仓，再打开此版本。",
                  L"方块仓", MB_ICONINFORMATION | MB_OK);
    }
    CloseHandle(instance_lock);
    return EXIT_SUCCESS;
  }
  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  RECT area{};
  SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
  const auto dpi = GetDpiForSystem();
  const int width = MulDiv(area.right - area.left, 96, dpi);
  const int height = MulDiv(area.bottom - area.top, 96, dpi);
  const int w = width > 1350 ? 1300 : width - 24;
  const int h = height > 900 ? 860 : height - 20;
  Win32Window::Point origin((width-w)/2, (height-h)/2);
  Win32Window::Size size(w, h);
  if (!window.Create(title, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (instance_lock) CloseHandle(instance_lock);
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
