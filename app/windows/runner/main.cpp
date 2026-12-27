#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "resource.h"
#include "utils.h"

namespace {

constexpr const wchar_t kWindowTitle[] = L"Hazelnut";

// Hazelnut läuft nach dem Schließen im Infobereich weiter. Ein zweiter Start
// holt dann das vorhandene Fenster, statt dieselben Datenbanken zu öffnen.
bool ShowRunningInstance() {
  HANDLE mutex = ::CreateMutex(nullptr, TRUE, L"Local\\synxrhyme.Hazelnut");
  if (::GetLastError() != ERROR_ALREADY_EXISTS) {
    return false;
  }
  HWND window = ::FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", kWindowTitle);
  if (window) {
    ::ShowWindow(window, ::IsIconic(window) ? SW_RESTORE : SW_SHOW);
    ::SetForegroundWindow(window);
  }
  // Wird die Sperre frei, war die andere Instanz gerade am Beenden: normal starten.
  return !mutex || ::WaitForSingleObject(mutex, 3000) == WAIT_TIMEOUT;
}

// hazelnut.exe --quit: beendet die laufende App, auch aus dem Infobereich.
int QuitRunningInstance() {
  HANDLE mutex = ::OpenMutex(SYNCHRONIZE, FALSE, L"Local\\synxrhyme.Hazelnut");
  if (!mutex) {
    return EXIT_SUCCESS;
  }
  HWND window = ::FindWindow(L"FLUTTER_RUNNER_WIN32_WINDOW", kWindowTitle);
  if (window) {
    ::PostMessage(window, WM_HAZELNUT_QUIT, 0, 0);
  }
  return ::WaitForSingleObject(mutex, 5000) == WAIT_TIMEOUT ? EXIT_FAILURE : EXIT_SUCCESS;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  if (::wcscmp(command_line, L"--quit") == 0) {
    return QuitRunningInstance();
  }
  if (ShowRunningInstance()) {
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
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(kWindowTitle, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  // Dart hat schon aufgeräumt (DesktopShell.quit). Der Abbau der Engine stürzte
  // hier ab, weil das Fenster noch Nachrichten an sie weitergab.
  ::TerminateProcess(::GetCurrentProcess(), EXIT_SUCCESS);
  return EXIT_SUCCESS;
}
