#include "flutter_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <shellapi.h>
#include <windowsx.h>
#include <optional>
#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "share_image.h"
#include "utils.h"

namespace {
flutter::EncodableValue ReadAppearance() {
  using Value = flutter::EncodableValue;
  flutter::EncodableMap settings;
  DWORD scale = 100;
  DWORD size = sizeof(scale);
  if (RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Accessibility",
                   L"TextScaleFactor", RRF_RT_REG_DWORD, nullptr, &scale,
                   &size) == ERROR_SUCCESS && scale >= 100) {
    settings[Value("scale")] = Value(static_cast<int32_t>(scale));
  }
  BOOL animate = TRUE;
  SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animate, 0);
  settings[Value("motion")] = Value(animate ? 1 : 0);
  DWORD transparency = 1;
  size = sizeof(transparency);
  RegGetValueW(HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
      L"EnableTransparency", RRF_RT_REG_DWORD, nullptr, &transparency, &size);
  wchar_t build[32]{};
  size = sizeof(build);
  RegGetValueW(HKEY_LOCAL_MACHINE,
      L"Software\\Microsoft\\Windows NT\\CurrentVersion", L"CurrentBuildNumber",
      RRF_RT_REG_SZ, nullptr, build, &size);
  settings[Value("transparency")] = Value(transparency && _wtoi(build) >= 22000 ? 1 : 0);
  HIGHCONTRASTW contrast{};
  contrast.cbSize = sizeof(contrast);
  if (SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0)
      && (contrast.dwFlags & HCF_HIGHCONTRASTON)) {
    auto add = [&](const char* name, int index) {
      const COLORREF rgb = GetSysColor(index);
      const int64_t argb = 0xff000000LL | (GetRValue(rgb) << 16) |
                          (GetGValue(rgb) << 8) | GetBValue(rgb);
      settings[Value(name)] = Value(argb);
    };
    add("window", COLOR_WINDOW);
    add("text", COLOR_WINDOWTEXT);
    add("button", COLOR_BTNFACE);
    add("buttonText", COLOR_BTNTEXT);
    add("disabled", COLOR_GRAYTEXT);
    add("highlight", COLOR_HIGHLIGHT);
    add("highlightText", COLOR_HIGHLIGHTTEXT);
  }
  return Value(settings);
}
// Match WindowFrame's logical dimensions. A normal overlapped window keeps
// system resize borders, shadows, Snap and Alt+Space.
constexpr UINT_PTR kViewSubclass = 1;
constexpr int kTitleHeight = 48;
constexpr int kNavigationWidth = 88;
constexpr int kCaptionWidth = 46;

LRESULT FrameHitTest(HWND hwnd, LPARAM point) {
  if (!(GetWindowLongPtrW(hwnd, GWL_STYLE) & WS_CAPTION)) return HTCLIENT;
  const UINT dpi = GetDpiForWindow(hwnd);
  POINT pt{GET_X_LPARAM(point), GET_Y_LPARAM(point)};
  ScreenToClient(hwnd, &pt);
  RECT rect{};
  GetClientRect(hwnd, &rect);
  if (pt.x < 0 || pt.x >= rect.right || pt.y < 0 ||
      pt.y >= MulDiv(kTitleHeight, dpi, 96)) return HTCLIENT;
  const int border = GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
                     GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
  if (!IsZoomed(hwnd) && pt.y < border) {
    if (pt.x < border) return HTTOPLEFT;
    if (pt.x >= rect.right - border) return HTTOPRIGHT;
    return HTTOP;
  }
  const LONG right = rect.right - pt.x;
  if (right > MulDiv(kCaptionWidth, dpi, 96) &&
      right <= MulDiv(2 * kCaptionWidth, dpi, 96)) return HTMAXBUTTON;
  if (pt.x >= MulDiv(kNavigationWidth, dpi, 96) &&
      right > MulDiv(3 * kCaptionWidth, dpi, 96)) return HTCAPTION;
  return HTCLIENT;
}

LRESULT CALLBACK ViewProc(HWND view, UINT message, WPARAM wp, LPARAM lp,
                          UINT_PTR id, DWORD_PTR) {
  if (message == WM_NCHITTEST && FrameHitTest(GetParent(view), lp) != HTCLIENT) {
    return HTTRANSPARENT;
  }
  if (message == WM_NCDESTROY) RemoveWindowSubclass(view, ViewProc, id);
  return DefSubclassProc(view, message, wp, lp);
}
}  // namespace

bool FlutterWindow::EnableFrame() {
  if (custom_frame_) return true;
  if (!SetWindowSubclass(flutter_controller_->view()->GetNativeWindow(),
                         ViewProc, kViewSubclass, 0)) return false;
  custom_frame_ = true;
  const MARGINS top{0, 0, 1, 0};
  DwmExtendFrameIntoClientArea(GetHandle(), &top);
  SetWindowPos(GetHandle(), nullptr, 0, 0, 0, 0, SWP_FRAMECHANGED | SWP_NOZORDER |
               SWP_NOACTIVATE | SWP_NOSIZE | SWP_NOMOVE);
  return true;
}

void FlutterWindow::NotifyFrame() {
  if (!channel_ || !custom_frame_) return;
  const HWND hwnd = GetHandle();
  const int flags = (GetActiveWindow() == hwnd ? 1 : 0) |
                    (IsZoomed(hwnd) ? 2 : 0) |
                    ((GetWindowLongPtrW(hwnd, GWL_STYLE) & WS_CAPTION) ? 0 : 4) |
                    (over_maximize_ ? 8 : 0);
  if (flags == last_frame_state_) return;
  last_frame_state_ = flags;
  channel_->InvokeMethod("frameState", std::make_unique<flutter::EncodableValue>(flags));
}

void FlutterWindow::UpdateSmallIcon(HWND hwnd, UINT dpi) {
  // Let the resource loader pick the exact 16/20/24/32 px frame for this DPI.
  const auto next = static_cast<HICON>(LoadImageW(
      GetModuleHandle(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      GetSystemMetricsForDpi(SM_CXSMICON, dpi),
      GetSystemMetricsForDpi(SM_CYSMICON, dpi), LR_DEFAULTCOLOR));
  if (!next) return;
  SendMessageW(hwnd, WM_SETICON, ICON_SMALL, reinterpret_cast<LPARAM>(next));
  if (small_icon_) DestroyIcon(small_icon_);
  small_icon_ = next;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  UpdateSmallIcon(GetHandle(), GetDpiForWindow(GetHandle()));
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
  using Value = flutter::EncodableValue;
  channel_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "collection/platform",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "busy") {
      downloading_ = std::get<bool>(*call.arguments());
      result->Success();
    } else if (call.method_name() == "clipboardImage") {
      auto data = ReadShareImage(GetHandle());
      if (data.empty()) result->Success();
      else result->Success(Value(std::move(data)));
    } else if (call.method_name() == "appearance") {
      result->Success(ReadAppearance());
    } else if (call.method_name() == "enableFrame") {
      result->Success(Value(EnableFrame()));
    } else if (call.method_name() == "frameReady") {
      // Dart starts listening after the first resize notification.
      last_frame_state_ = -1;
      NotifyFrame();
      result->Success();
    } else if (call.method_name() == "caption") {
      const auto& action = std::get<std::string>(*call.arguments());
      const auto hwnd = GetHandle();
      const WPARAM command = action == "close" ? SC_CLOSE :
                              action == "minimize" ? SC_MINIMIZE :
                              IsZoomed(hwnd) ? SC_RESTORE : SC_MAXIMIZE;
      result->Success();
      PostMessageW(hwnd, WM_SYSCOMMAND, command, 0);
    } else if (call.method_name() == "dirty") {
      dirty_ = std::get<bool>(*call.arguments());
      result->Success();
    } else if (call.method_name() == "exitConfirmed") {
      confirmed_ = true;
      result->Success();
      PostMessage(GetHandle(), WM_CLOSE, 0, 0);
    } else {
      result->NotImplemented();
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  DragAcceptFiles(GetHandle(), TRUE);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (custom_frame_ && flutter_controller_) {
    RemoveWindowSubclass(flutter_controller_->view()->GetNativeWindow(),
                         ViewProc, kViewSubclass);
    custom_frame_ = false;
  }
  if (small_icon_) {
    DestroyIcon(small_icon_);
    small_icon_ = nullptr;
  }
  channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_DROPFILES) {
    const auto files = reinterpret_cast<HDROP>(wparam);
    const UINT length = DragQueryFileW(files, 0, nullptr, 0);
    std::wstring name(length + 1, L'\0');
    const UINT copied = DragQueryFileW(files, 0, name.data(), length + 1);
    DragFinish(files);
    if (channel_ && copied) {
      channel_->InvokeMethod("dropImage", std::make_unique<flutter::EncodableValue>(
          Utf8FromUtf16(name.c_str())));
    }
    return 0;
  }
  if (message == WM_DPICHANGED) UpdateSmallIcon(hwnd, HIWORD(wparam));
  if (custom_frame_) {
    switch (message) {
      case WM_NCCALCSIZE:
        if (wparam && (GetWindowLongPtrW(hwnd, GWL_STYLE) & WS_CAPTION)) {
          auto& client = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0];
          const RECT proposed = client;
          DefWindowProcW(hwnd, message, wparam, lparam);
          // A maximized window extends beyond the work area by its resize border.
          client.top = proposed.top + (IsZoomed(hwnd) ? client.left - proposed.left : 0);
          return 0;
        }
        break;
      case WM_NCHITTEST: {
        const LRESULT hit = FrameHitTest(hwnd, lparam);
        if (hit != HTCLIENT) return hit;
        break;
      }
      case WM_NCMOUSEMOVE:
        if (over_maximize_ != (wparam == HTMAXBUTTON)) {
          over_maximize_ = wparam == HTMAXBUTTON;
          if (over_maximize_) {
            TRACKMOUSEEVENT track{sizeof(track), TME_LEAVE | TME_NONCLIENT, hwnd, 0};
            TrackMouseEvent(&track);
          }
          NotifyFrame();
        }
        break;
      case WM_NCMOUSELEAVE:
        over_maximize_ = false;
        NotifyFrame();
        break;
      case WM_ACTIVATE:
      case WM_SIZE:
      case WM_STYLECHANGED:
        NotifyFrame();
        break;
    }
  }
  if (channel_ && (message == WM_SETTINGCHANGE || message == WM_SYSCOLORCHANGE ||
                   message == WM_THEMECHANGED || message == WM_DWMCOLORIZATIONCOLORCHANGED)) {
    channel_->InvokeMethod("appearanceChanged", nullptr);
  }
  if (channel_ && message == WM_CLOSE && !confirmed_ &&
      (dirty_ || downloading_)) {
    // A close request from the taskbar can arrive while minimized.
    if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
    channel_->InvokeMethod("requestExit", nullptr);
    return 0;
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
    case kRestoreCollectionWindow:
      if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
      SetForegroundWindow(hwnd);
      return 0;
    case WM_GETMINMAXINFO: {
      auto size = reinterpret_cast<MINMAXINFO*>(lparam);
      const auto dpi = GetDpiForWindow(hwnd);
      size->ptMinTrackSize.x = MulDiv(480, dpi, 96);
      size->ptMinTrackSize.y = MulDiv(510, dpi, 96);
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
