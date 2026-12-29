#pragma once
#include <windows.h>
#include <shellapi.h>
#include <string>
#include <string_view>
#include "verification_page.h"

// 官网和商城链接只接受固定的页面名和商品 UUID，不附带登录码、账号或游戏目录。
namespace account_browser {
inline constexpr const wchar_t* Target(std::string_view page) {
  if (page == "microsoft") return L"https://account.microsoft.com/";
  if (page == "xbox") return L"https://www.xbox.com/";
  if (page == "marketplace") return L"https://dpswxz.com/bedrock";
  return verification::Target(page);
}

inline bool ValidOffer(std::string_view id) {
  if (id.size() != 36 || id == "00000000-0000-0000-0000-000000000000") return false;
  for (size_t i=0; i<id.size(); ++i) {
    const bool dash = i==8 || i==13 || i==18 || i==23;
    if (dash ? id[i]!='-' : std::string_view("0123456789abcdefABCDEF").find(id[i])==std::string_view::npos)
      return false;
  }
  return true;
}

// 仅由用户在下载方式窗口明确选择后才调用游戏协议。
inline bool OpenOffer(HWND owner, std::string_view id, bool game, std::string_view language,
                      decltype(&::ShellExecuteW) launch = &::ShellExecuteW) {
  if (!id.empty() && !ValidOffer(id)) return false;
  std::wstring target;
  if (game) {
    target = id.empty() ? L"minecraft://openStore?openMarketplaceInventory=Owned"
                        : L"minecraft://openStore?showStoreOffer=";
  } else {
    // 只使用固定的官网路径，不将外部传入的语言代码直接拼入链接。
    target = L"https://www.minecraft.net/";
    target += language == "en" ? L"en-us" : language == "ja" ? L"ja-jp" : L"zh-hans";
    target += id.empty() ? L"/marketplace" : L"/marketplace/pdp?id=";
  }
  for (const char c : id) target += static_cast<wchar_t>(c);
  return reinterpret_cast<INT_PTR>(launch(owner, L"open", target.c_str(), nullptr, nullptr, SW_SHOWNORMAL)) > 32;
}

inline bool Open(HWND owner, std::string_view page, decltype(&::ShellExecuteW) launch = &::ShellExecuteW) {
  const auto* url = Target(page);
  if (!url) return false;
  const auto result = launch(owner, L"open", url, nullptr, nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(result) > 32;
}
}  // namespace account_browser
