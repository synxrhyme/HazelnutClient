#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cwchar>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

// Windows trennt das Design der Apps (Titelleiste) von dem der Taskleiste.
bool IsLight(const wchar_t* value) {
  DWORD light = 0;
  DWORD size = sizeof(light);
  ::RegGetValue(HKEY_CURRENT_USER,
                L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                value, RRF_RT_REG_DWORD, nullptr, &light, &size);
  return light != 0;
}

bool IsTaskbarLight() { return IsLight(L"SystemUsesLightTheme"); }

void SetLogo(HWND window, WPARAM type, int metric, bool light) {
  const int size = ::GetSystemMetricsForDpi(metric, ::GetDpiForWindow(window));
  HANDLE icon = ::LoadImage(
      ::GetModuleHandle(nullptr),
      MAKEINTRESOURCE(light ? IDI_LOGO_BLACK : IDI_LOGO_WHITE), IMAGE_ICON,
      size, size, LR_SHARED);
  ::SendMessage(window, WM_SETICON, type, reinterpret_cast<LPARAM>(icon));
}

// Klein für die Titelleiste, groß für die Taskleiste.
void UpdateLogos(HWND window) {
  SetLogo(window, ICON_SMALL, SM_CXSMICON, IsLight(L"AppsUseLightTheme"));
  SetLogo(window, ICON_BIG, SM_CXICON, IsTaskbarLight());
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  taskbar_channel_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(), "hazelnut/taskbar",
      &flutter::StandardMethodCodec::GetInstance());
  taskbar_channel_->SetMethodCallHandler([](const auto& call, auto result) {
    result->Success(flutter::EncodableValue(IsTaskbarLight()));
  });
  UpdateLogos(GetHandle());

  // Das Fenster zeigt DesktopShell.init: beim Autostart bleibt es versteckt.

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    taskbar_channel_ = nullptr;
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_DPICHANGED ||
      (message == WM_SETTINGCHANGE && lparam &&
       ::wcscmp(reinterpret_cast<LPCWSTR>(lparam), L"ImmersiveColorSet") == 0)) {
    UpdateLogos(hwnd);
    if (taskbar_channel_) {
      taskbar_channel_->InvokeMethod(
          "changed", std::make_unique<flutter::EncodableValue>(IsTaskbarLight()));
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
