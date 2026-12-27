#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <cwchar>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

DWORD ReadSetting(const wchar_t* key, const wchar_t* value) {
  DWORD data = 0;
  DWORD size = sizeof(data);
  ::RegGetValue(HKEY_CURRENT_USER, key, value, RRF_RT_REG_DWORD, nullptr, &data, &size);
  return data;
}

// Aktive Titelleisten können die Akzentfarbe tragen, sonst folgen sie dem App-Design.
bool IsTitleBarLight(bool active) {
  constexpr wchar_t kDwm[] = L"Software\\Microsoft\\Windows\\DWM";
  if (active && ReadSetting(kDwm, L"ColorPrevalence")) {
    const DWORD color = ReadSetting(kDwm, L"AccentColor");  // 0xAABBGGRR
    return GetRValue(color) * 299 + GetGValue(color) * 587 + GetBValue(color) * 114 > 128000;
  }
  return ReadSetting(L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                     L"AppsUseLightTheme") != 0;
}

void SetIcon(HWND window, WPARAM type, int metric, int resource) {
  const int size = ::GetSystemMetricsForDpi(metric, ::GetDpiForWindow(window));
  HANDLE icon = ::LoadImage(::GetModuleHandle(nullptr), MAKEINTRESOURCE(resource),
                            IMAGE_ICON, size, size, LR_SHARED);
  ::SendMessage(window, WM_SETICON, type, reinterpret_cast<LPARAM>(icon));
}

// Klein für die Titelleiste ohne Hintergrund, groß für Taskleiste und Alt+Tab.
void UpdateIcons(HWND window, bool active) {
  SetIcon(window, ICON_SMALL, SM_CXSMICON, IsTitleBarLight(active) ? IDI_LOGO_BLACK : IDI_LOGO_WHITE);
  SetIcon(window, ICON_BIG, SM_CXICON, IDI_APP_ICON);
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
  channel_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(), "hazelnut/window",
      &flutter::StandardMethodCodec::GetInstance());
  url_channel_ = std::make_unique<flutter::MethodChannel<>>(
      flutter_controller_->engine()->messenger(), "hazelnut/open_url",
      &flutter::StandardMethodCodec::GetInstance());
  url_channel_->SetMethodCallHandler([](const auto& call, auto result) {
    // Nur Webadressen: ShellExecute würde sonst auch Programme starten.
    const auto* url = std::get_if<std::string>(call.arguments());
    if (!url || url->rfind("https://", 0) != 0) {
      result->Error("bad_url");
      return;
    }
    const std::wstring wide(url->begin(), url->end());  // Adressen sind ASCII
    const auto code = reinterpret_cast<INT_PTR>(
        ::ShellExecute(nullptr, L"open", wide.c_str(), nullptr, nullptr, SW_SHOWNORMAL));
    if (code > 32) {
      result->Success();
    } else {
      result->Error("open_failed");
    }
  });
  UpdateIcons(GetHandle(), false);

  // Das Fenster zeigt DesktopShell.init: beim Autostart bleibt es versteckt.

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    channel_ = nullptr;
    url_channel_ = nullptr;
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_HAZELNUT_QUIT && channel_) {
    channel_->InvokeMethod("quit", nullptr);
    return 0;
  }
  if (message == WM_NCACTIVATE) {
    UpdateIcons(hwnd, wparam != 0);
  } else if (message == WM_DPICHANGED || message == WM_DWMCOLORIZATIONCOLORCHANGED ||
      (message == WM_SETTINGCHANGE && lparam &&
       ::wcscmp(reinterpret_cast<LPCWSTR>(lparam), L"ImmersiveColorSet") == 0)) {
    UpdateIcons(hwnd, ::GetForegroundWindow() == hwnd);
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
