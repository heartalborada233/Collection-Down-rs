#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <string>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Only one instance may drive the local download queue.
  HANDLE instance_lock = CreateMutexW(nullptr, FALSE,
      L"Local\\com.heartalborada.collection_down.desktop");
  if (instance_lock && GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND previous = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Collection Down");
    if (previous) {
      DWORD pid = 0;
      GetWindowThreadProcessId(previous, &pid);
      AllowSetForegroundWindow(pid);
      PostMessageW(previous, kRestoreCollectionWindow, 0, 0);
    }
    CloseHandle(instance_lock);
    return EXIT_SUCCESS;
  }

#ifdef _DEBUG
  // media_kit 1.2.6 caches a native pointer for Dart hot restarts by PID.
  // A recycled PID can refer to a dead process. Reset only this process's
  // debug marker at cold start, before Dart creates the first player.
  wchar_t temp[MAX_PATH + 1]{};
  const DWORD length = GetTempPathW(MAX_PATH + 1, temp);
  if (length > 0 && length <= MAX_PATH) {
    const auto marker = std::wstring(temp) +
        L"com.alexmercerind.media_kit.NativeReferenceHolder." +
        std::to_wstring(GetCurrentProcessId());
    DeleteFileW(marker.c_str());
  }
#endif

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
  if (!window.Create(L"Collection Down", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (instance_lock) CloseHandle(instance_lock);
  return EXIT_SUCCESS;
}
