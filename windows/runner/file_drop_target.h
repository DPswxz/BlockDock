#pragma once

#include <windows.h>
#include <ole2.h>
#include <shellapi.h>
#include <wrl/implements.h>

#include <functional>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace blockdock {

using FilePaths = std::vector<std::wstring>;

// 与安装器的输入类型保持一致。悬停时只查名称和属性，不读取或解压文件。
inline bool IsModPath(const std::wstring& path) {
  const DWORD attributes = GetFileAttributesW(path.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES) return false;
  if (attributes & FILE_ATTRIBUTE_DIRECTORY) {
    const auto manifest = GetFileAttributesW((path + L"\\manifest.json").c_str());
    return manifest != INVALID_FILE_ATTRIBUTES && !(manifest & FILE_ATTRIBUTE_DIRECTORY);
  }
  const auto dot = path.find_last_of(L'.');
  if (dot == std::wstring::npos) return false;
  const auto* ext = path.c_str() + dot;
  return !_wcsicmp(ext, L".mcaddon") || !_wcsicmp(ext, L".mcpack") ||
         !_wcsicmp(ext, L".zip");
}

inline FilePaths ReadDropPaths(HDROP drop) {
  FilePaths paths;
  const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  for (UINT i = 0; i < count; ++i) {
    const UINT length = DragQueryFileW(drop, i, nullptr, 0);
    if (!length || length > 32767) return {};
    std::wstring path(length, L'\0');
    if (DragQueryFileW(drop, i, path.data(), length + 1) != length) return {};
    paths.push_back(std::move(path));
  }
  return paths;
}

// CF_HDROP 属于 STGMEDIUM，必须用 ReleaseStgMedium 而非 DragFinish 释放。
inline FilePaths ReadDropPaths(IDataObject* data) {
  FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  STGMEDIUM medium{};
  if (!data || FAILED(data->GetData(&format, &medium))) return {};
  FilePaths paths;
  if (medium.tymed == TYMED_HGLOBAL && medium.hGlobal) {
    paths = ReadDropPaths(reinterpret_cast<HDROP>(medium.hGlobal));
  }
  ReleaseStgMedium(&medium);
  return paths;
}

inline bool IsModDrop(const FilePaths& paths) {
  if (paths.empty()) return false;
  for (const auto& path : paths) {
    if (!IsModPath(path)) return false;
  }
  return true;
}

// 在 Flutter 子窗口注册，覆盖整个客户区，不含标题栏。只反馈复制操作，
// 从不请求资源管理器移动或删除原文件。
class FileDropTarget final : public Microsoft::WRL::RuntimeClass<
    Microsoft::WRL::RuntimeClassFlags<Microsoft::WRL::ClassicCom>, IDropTarget> {
 public:
  using Hover = std::function<void(std::optional<bool>)>;
  using Submit = std::function<void(const FilePaths&)>;
  FileDropTarget(Hover hover, Submit submit)
      : hover_(std::move(hover)), submit_(std::move(submit)) {}

  void Disconnect() {
    hover_ = nullptr;
    submit_ = nullptr;
    tracking_ = valid_ = false;
  }

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD, POINTL, DWORD* effect) override {
    if (!effect) return E_POINTER;
    const auto paths = ReadDropPaths(data);
    tracking_ = hover_ && !paths.empty();
    valid_ = tracking_ && (*effect & DROPEFFECT_COPY) && IsModDrop(paths);
    if (tracking_) hover_(valid_);
    *effect = valid_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD, POINTL, DWORD* effect) override {
    if (!effect) return E_POINTER;
    *effect = valid_ ? (*effect & DROPEFFECT_COPY) : DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    if (tracking_) hover_(std::nullopt);
    tracking_ = valid_ = false;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD, POINTL, DWORD* effect) override {
    const bool accepting = valid_ && effect && (*effect & DROPEFFECT_COPY);
    DragLeave();
    if (!effect) return E_POINTER;
    *effect = DROPEFFECT_NONE;
    if (accepting) {
      // 以松手时实际收到的整批文件为准，不能只安装混合选择中的一部分。
      const auto paths = ReadDropPaths(data);
      if (submit_ && IsModDrop(paths)) {
        *effect = DROPEFFECT_COPY;
        submit_(paths);
      }
    }
    return S_OK;
  }

 private:
  Hover hover_;
  Submit submit_;
  bool tracking_ = false;
  bool valid_ = false;
};

}  // namespace blockdock
