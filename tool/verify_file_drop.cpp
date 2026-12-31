// 仅使用临时目录和内存中的 OLE 拖放数据，不打开应用或访问基岩版目录。
#include "../windows/runner/file_drop_target.h"
#include <shlobj.h>
#include <cstdio>
#include <filesystem>
#include <fstream>

namespace {
using blockdock::FilePaths;
using Microsoft::WRL::ComPtr;
namespace fs = std::filesystem;

ComPtr<IDataObject> DragData(const FilePaths& paths) {
  ComPtr<IDataObject> data;
  if (FAILED(SHCreateDataObject(nullptr, 0, nullptr, nullptr, IID_PPV_ARGS(&data)))) return {};
  if (paths.empty()) return data;
  std::wstring names;
  for (const auto& path : paths) {
    names += path;
    names += L'\0';
  }
  const auto size = (names.size() + 1) * sizeof(wchar_t);
  STGMEDIUM medium{};
  medium.tymed = TYMED_HGLOBAL;
  medium.hGlobal = GlobalAlloc(GHND, sizeof(DROPFILES) + size);
  auto* files = static_cast<DROPFILES*>(GlobalLock(medium.hGlobal));
  if (!files) {
    GlobalFree(medium.hGlobal);
    return {};
  }
  files->pFiles = sizeof(DROPFILES);
  files->fWide = TRUE;
  memcpy(files + 1, names.c_str(), size);
  GlobalUnlock(medium.hGlobal);
  FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  if (FAILED(data->SetData(&format, &medium, TRUE))) {
    ReleaseStgMedium(&medium);
    return {};
  }
  return data;
}

int Check(const fs::path& root, HWND window) {
  const auto pack = root / L"测试.McPaCk";
  const auto archive = root / L"Pack 2.zip";
  const auto addon = root / L"3.mcaddon";
  const auto folder = root / L"mod";
  const auto world = root / L"map.mcworld";
  fs::create_directory(folder);
  for (const auto& path : {pack, archive, addon, world, folder / L"manifest.json"}) {
    if (!std::ofstream(path)) return 1;
  }
  const FilePaths paths{pack.wstring(), archive.wstring(), addon.wstring(), folder.wstring()};
  auto valid = DragData(paths);
  auto mixed = DragData({pack.wstring(), world.wstring()});
  auto empty = DragData({});
  if (!valid || !mixed || !empty || blockdock::ReadDropPaths(valid.Get()) != paths) return 2;
  if (blockdock::IsModPath(root.wstring()) || blockdock::IsModPath(world.wstring())) return 3;

  std::string events;
  auto target = Microsoft::WRL::Make<blockdock::FileDropTarget>(
      [&](std::optional<bool> valid_hover) {
        events += !valid_hover.has_value() ? "leave " : (*valid_hover ? "accept " : "reject ");
      },
      [&](const FilePaths& submitted) { events += submitted == paths ? "drop " : "wrong "; });
  if (!target || FAILED(RegisterDragDrop(window, target.Get()))) return 4;
  if (FAILED(RevokeDragDrop(window))) return 5;
  auto enter = [&](IDataObject* data, DWORD mask = DROPEFFECT_COPY | DROPEFFECT_MOVE) {
    target->DragEnter(data, 0, {}, &mask);
    return mask;
  };
  auto drop = [&](IDataObject* data) {
    DWORD mask = DROPEFFECT_COPY | DROPEFFECT_MOVE;
    target->Drop(data, 0, {}, &mask);
    return mask;
  };
  if (enter(empty.Get()) != DROPEFFECT_NONE || !events.empty()) return 6;
  if (enter(valid.Get()) != DROPEFFECT_COPY) return 7;
  DWORD effect = DROPEFFECT_COPY | DROPEFFECT_MOVE;
  target->DragOver(0, {}, &effect);
  if (effect != DROPEFFECT_COPY || events != "accept ") return 8;
  target->DragLeave();
  if (events != "accept leave " || drop(valid.Get()) != DROPEFFECT_NONE) return 9;
  events.clear();
  if (enter(valid.Get()) != DROPEFFECT_COPY || drop(valid.Get()) != DROPEFFECT_COPY ||
      events != "accept leave drop ") return 10;
  events.clear();
  if (enter(mixed.Get()) != DROPEFFECT_NONE || drop(mixed.Get()) != DROPEFFECT_NONE ||
      events != "reject leave ") return 11;
  events.clear();
  if (enter(valid.Get(), DROPEFFECT_MOVE) != DROPEFFECT_NONE) return 12;
  target->DragLeave();
  if (events != "reject leave ") return 13;
  events.clear();
  if (enter(valid.Get()) != DROPEFFECT_COPY) return 14;
  fs::remove(folder / L"manifest.json");
  if (drop(valid.Get()) != DROPEFFECT_NONE || events != "accept leave ") return 15;
  events.clear();
  target->Disconnect();
  if (enter(mixed.Get()) != DROPEFFECT_NONE || !events.empty()) return 16;
  return 0;
}
}  // namespace

int main() {
  if (FAILED(OleInitialize(nullptr))) return 20;
  const auto root = fs::temp_directory_path() /
                    (L"blockdock-drop-" + std::to_wstring(GetCurrentProcessId()));
  if (!fs::create_directory(root)) return 21;
  const auto window = CreateWindowW(L"STATIC", nullptr, 0, 0, 0, 0, 0, HWND_MESSAGE,
                                    nullptr, GetModuleHandleW(nullptr), nullptr);
  const int result = window ? Check(root, window) : 22;
  if (window) DestroyWindow(window);
  for (const auto& relative : {L"测试.McPaCk", L"Pack 2.zip", L"3.mcaddon", L"map.mcworld",
                               L"mod/manifest.json", L"mod"}) {
    fs::remove(root / relative);
  }
  fs::remove(root);
  OleUninitialize();
  if (result) std::printf("File drop check failed: %d\n", result);
  return result;
}
