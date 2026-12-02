#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <type_traits>

#include "app_privacy_channel.h"
#include "flutter/generated_plugin_registrant.h"

namespace {

using ClipboardMemory =
    std::unique_ptr<std::remove_pointer_t<HGLOBAL>, decltype(&GlobalFree)>;

bool PublishClipboardData(UINT format, ClipboardMemory& data) {
  if (!SetClipboardData(format, data.get())) {
    return false;
  }
  data.release();  // Windows owns the memory after a successful transfer.
  return true;
}

bool WriteSensitiveExport(HWND window, const std::string& text) {
  const UINT exclude_format = RegisterClipboardFormatW(
      L"ExcludeClipboardContentFromMonitorProcessing");
  const int text_size =
      MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.c_str(), -1,
                          nullptr, 0);
  if (!exclude_format || text_size == 0) {
    return false;
  }

  ClipboardMemory exclusion(GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT,
                                         sizeof(DWORD)),
                            GlobalFree);
  ClipboardMemory unicode_text(
      GlobalAlloc(GMEM_MOVEABLE, sizeof(wchar_t) * text_size), GlobalFree);
  if (!exclusion || !unicode_text) {
    return false;
  }

  auto* destination = static_cast<wchar_t*>(GlobalLock(unicode_text.get()));
  if (!destination) {
    return false;
  }
  const int written =
      MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.c_str(), -1,
                          destination, text_size);
  GlobalUnlock(unicode_text.get());
  if (written != text_size || !OpenClipboard(window)) {
    return false;
  }

  const bool copied = EmptyClipboard() &&
                      PublishClipboardData(exclude_format, exclusion) &&
                      PublishClipboardData(CF_UNICODETEXT, unicode_text);
  CloseClipboard();
  return copied;
}

const flutter::EncodableValue* FindArgument(
    const flutter::EncodableMap& arguments, const char* key) {
  const auto match = arguments.find(flutter::EncodableValue(key));
  return match == arguments.end() ? nullptr : &match->second;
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

  app_privacy_channel_ = std::make_unique<AppPrivacyChannel>(
      GetHandle(), flutter_controller_->engine()->messenger());
  if (!app_privacy_channel_->Initialize()) {
    return false;
  }

  export_clipboard_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.timberpile.boorusama/export_clipboard",
          &flutter::StandardMethodCodec::GetInstance());
  export_clipboard_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "writeExport") {
          result->NotImplemented();
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (!arguments) {
          result->Error("invalid_export");
          return;
        }
        const auto* sensitive =
            std::get_if<bool>(FindArgument(*arguments, "sensitive"));
        const auto* mime_type =
            std::get_if<std::string>(FindArgument(*arguments, "mimeType"));
        const auto* text =
            std::get_if<std::string>(FindArgument(*arguments, "text"));
        if (!sensitive || !text || !mime_type ||
            *mime_type != "application/vnd.boorusama.export") {
          result->Error("invalid_export");
          return;
        }
        if (!*sensitive) {
          result->NotImplemented();  // Use Flutter's ordinary clipboard path.
          return;
        }
        if (WriteSensitiveExport(GetHandle(), *text)) {
          result->Success();
        } else {
          result->Error("clipboard_write_failed");
        }
      });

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
  if (export_clipboard_channel_) {
    export_clipboard_channel_->SetMethodCallHandler(nullptr);
    export_clipboard_channel_.reset();
  }
  app_privacy_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  switch (message) {
    case WM_ACTIVATE:
      if (app_privacy_channel_) {
        app_privacy_channel_->SetAppActive(LOWORD(wparam) != WA_INACTIVE);
      }
      break;
    case WM_SIZE:
      if (app_privacy_channel_) {
        app_privacy_channel_->Resize();
      }
      break;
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
