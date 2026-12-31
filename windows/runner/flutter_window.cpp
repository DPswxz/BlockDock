#include "flutter_window.h"
#include "account_browser.h"
#include "market_bridge.h"
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <shellapi.h>
#include <wrl/client.h>
#include <memory>
#include <optional>
#include "utils.h"
#include "window_title.h"
#include "flutter/generated_plugin_registrant.h"

using Microsoft::WRL::ComPtr;
using Value = flutter::EncodableValue;
using List = flutter::EncodableList;
using Channel = flutter::MethodChannel<Value>;
static constexpr char kChannel[] = "blockdock/windows";

const wchar_t* BlockDockTitle(const std::string& code) {
  static const auto version = std::to_wstring(FLUTTER_VERSION_MAJOR) + L"." +
                              std::to_wstring(FLUTTER_VERSION_MINOR) + L"." +
                              std::to_wstring(FLUTTER_VERSION_PATCH);
  static const auto en = blockdock::WindowTitle("en", version);
  static const auto ja = blockdock::WindowTitle("ja", version);
  static const auto zh = blockdock::WindowTitle("zh", version);
  return (code == "en" ? en : code == "ja" ? ja : zh).c_str();
}

static List PickPaths(HWND owner, bool folder) {
  ComPtr<IFileOpenDialog> dialog;
  List paths;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_ALL,
                              IID_PPV_ARGS(&dialog)))) return paths;
  DWORD options = 0;
  dialog->GetOptions(&options);
  dialog->SetOptions(options | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR |
      (folder ? FOS_PICKFOLDERS : FOS_ALLOWMULTISELECT | FOS_FILEMUSTEXIST));
  const COMDLG_FILTERSPEC types[] = {{L"Bedrock Add-Ons", L"*.mcaddon;*.mcpack;*.zip"}};
  if (!folder) dialog->SetFileTypes(1, types);
  if (FAILED(dialog->Show(owner))) return paths;
  ComPtr<IShellItemArray> result;
  if (FAILED(dialog->GetResults(&result))) return paths;
  DWORD count = 0;
  result->GetCount(&count);
  for (DWORD i = 0; i < count; ++i) {
    ComPtr<IShellItem> item;
    PWSTR path = nullptr;
    if (SUCCEEDED(result->GetItemAt(i, &item)) &&
        SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) {
      paths.emplace_back(Utf8FromUtf16(path));
      CoTaskMemFree(path);
    }
  }
  return paths;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project) : project_(project) {}
FlutterWindow::~FlutterWindow() { RevokeDropTarget(); }

void FlutterWindow::SubmitFiles(const blockdock::FilePaths& paths) {
  List files;
  for (const auto& path : paths) {
    const auto utf8 = Utf8FromUtf16(path.c_str());
    if (utf8.empty()) return;
    files.emplace_back(utf8);
  }
  Channel channel(flutter_controller_->engine()->messenger(), kChannel,
                  &flutter::StandardMethodCodec::GetInstance());
  channel.InvokeMethod("drop", std::make_unique<Value>(files));
}

void FlutterWindow::RevokeDropTarget() {
  if (!drop_target_) return;
  drop_target_->Disconnect();
  RevokeDragDrop(flutter_controller_->view()->GetNativeWindow());
  drop_target_.Reset();
  OleUninitialize();
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) return false;
  RECT frame = GetClientArea();
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) return false;
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  if (SUCCEEDED(OleInitialize(nullptr))) {
    auto target = Microsoft::WRL::Make<blockdock::FileDropTarget>(
        [this](std::optional<bool> valid) {
          Channel feedback(flutter_controller_->engine()->messenger(), kChannel,
                           &flutter::StandardMethodCodec::GetInstance());
          if (valid.has_value()) {
            feedback.InvokeMethod("dragEnter", std::make_unique<Value>(*valid));
          } else {
            feedback.InvokeMethod("dragLeave", nullptr);
          }
        },
        [this](const blockdock::FilePaths& paths) { SubmitFiles(paths); });
    if (target && SUCCEEDED(RegisterDragDrop(
                      flutter_controller_->view()->GetNativeWindow(), target.Get()))) {
      drop_target_ = std::move(target);
    } else {
      OleUninitialize();
    }
  }
  // 仅在 OLE 无法注册时保留旧接口，避免重复安装同一批文件。
  if (!drop_target_) DragAcceptFiles(GetHandle(), TRUE);
  Channel channel(flutter_controller_->engine()->messenger(), kChannel,
                  &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([this, language = std::make_shared<std::string>("zh")](const auto& call, auto result) {
    if (call.method_name() == "language") {
      const auto* code = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (code) {
        *language = *code;
        SetWindowTextW(GetHandle(), BlockDockTitle(*code));
      }
      result->Success();
    } else if (call.method_name() == "files" || call.method_name() == "folder") {
      result->Success(Value(PickPaths(GetHandle(), call.method_name() == "folder")));
    } else if (call.method_name() == "marketplace") {
      const auto args = call.arguments() ? std::get_if<List>(call.arguments()) : nullptr;
      if (!args || args->size() != 3 ||
          !std::holds_alternative<std::string>(args->at(0)) ||
          !std::holds_alternative<std::string>(args->at(1)) ||
          !std::holds_alternative<std::string>(args->at(2))) {
        result->Error("marketplace", "参数无效");
        return;
      }
      result->Success(Value(MarketplaceCall(std::get<std::string>(args->at(0)),
                                         std::get<std::string>(args->at(1)),
                                         std::get<std::string>(args->at(2)))));
    } else if (call.method_name() == "offerWeb" || call.method_name() == "offerGame") {
      const auto id = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      const bool game = call.method_name() == "offerGame";
      if (!id || !account_browser::OpenOffer(GetHandle(), *id, game, *language)) {
        result->Error("offer", game ? "无法启动基岩版，请检查 Minecraft 安装和协议关联。"
                                    : "无法打开官网，请检查系统默认浏览器。");
      } else {
        result->Success();
      }
    } else if (call.method_name() == "openBrowser") {
      const auto page = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (!page || !account_browser::Open(GetHandle(), *page)) {
        result->Error("browser", "无法打开网页，请在 Windows 设置中检查默认浏览器。");
      } else {
        result->Success();
      }
    } else {
      result->NotImplemented();
    }
  });
  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });
  flutter_controller_->ForceRedraw();
  return true;
}

void FlutterWindow::OnDestroy() {
  RevokeDropTarget();
  StopMarketplace();
  flutter_controller_.reset();
  Win32Window::OnDestroy();
}

LRESULT FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                                      WPARAM const wparam, LPARAM const lparam) noexcept {
  if (message == WM_GETMINMAXINFO) {
    auto info = reinterpret_cast<MINMAXINFO*>(lparam);
    const UINT dpi = GetDpiForWindow(hwnd);
    info->ptMinTrackSize = {MulDiv(880, dpi, 96), MulDiv(570, dpi, 96)};
    return 0;
  }
  if (flutter_controller_) {
    if (message == WM_DROPFILES) {
      auto drop = reinterpret_cast<HDROP>(wparam);
      const auto paths = blockdock::ReadDropPaths(drop);
      DragFinish(drop);
      if (!drop_target_ && blockdock::IsModDrop(paths)) SubmitFiles(paths);
      return 0;
    }
    auto result = flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam, lparam);
    if (result) return *result;
    if (message == WM_FONTCHANGE) flutter_controller_->engine()->ReloadSystemFonts();
  }
  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
