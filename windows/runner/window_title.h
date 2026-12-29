#pragma once
#include <string>
#include <string_view>

namespace blockdock {
inline std::wstring WindowTitle(std::string_view language, const std::wstring& version) {
  if (language == "en") return L"BlockDock " + version + L"  Minecraft Bedrock Mod Manager";
  if (language == "ja") return L"BlockDock " + version + L"  Minecraft 統合版 Mod 管理";
  return L"方块仓 " + version + L"  Minecraft 基岩版模组管理器";
}

// The mutex is shared across releases. Older titles also had a middle dot.
inline bool IsWindowTitle(std::wstring title) {
  const auto start = title.find_first_of(L"0123456789");
  if (start == std::wstring::npos) return false;
  const auto end = title.find_first_not_of(L"0123456789.", start);
  if (end == std::wstring::npos) return false;
  const auto version = title.substr(start, end - start);
  if (title.compare(end, 5, L"  \u00b7  ") == 0) title.erase(end, 3);
  return title == WindowTitle("zh", version) || title == WindowTitle("en", version) ||
         title == WindowTitle("ja", version);
}
}  // namespace blockdock
