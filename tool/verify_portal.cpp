// 默认浏览器入口检查。模拟 Shell 调用，不打开标签页、不访问用户的浏览记录。
#include "../windows/runner/account_browser.h"
#include "../windows/runner/window_title.h"
#include <shlwapi.h>
#include <cstdio>
#include <string>

namespace {
std::wstring opened;
int calls = 0;
INT_PTR status = 33;

HINSTANCE WINAPI Record(HWND, LPCWSTR verb, LPCWSTR url, LPCWSTR args, LPCWSTR dir, int show) {
  ++calls;
  if (!verb || std::wstring_view(verb) != L"open" || !url || args || dir || show != SW_SHOWNORMAL)
    return nullptr;
  opened = url;
  return reinterpret_cast<HINSTANCE>(status);
}
}  // namespace

int main() {
  for (const auto* code : {"zh", "ja", "en"}) {
    const auto current = blockdock::WindowTitle(code, L"1.2.3");
    if (current.find(L"1.2.3  Minecraft ") == std::wstring::npos ||
        !blockdock::IsWindowTitle(current)) return 20;
  }
  if (!blockdock::IsWindowTitle(L"BlockDock 1.6.29  \u00b7  Minecraft Bedrock Mod Manager") ||
      blockdock::IsWindowTitle(L"BlockDock 1.6.29  Minecraft") ||
      blockdock::IsWindowTitle(L"Other 1.2.3  Minecraft Bedrock Mod Manager")) return 21;
  std::puts("Current and legacy window titles passed.");
  using account_browser::Open;
  if (!Open(nullptr, "link", Record) || opened != L"https://www.microsoft.com/link") return 1;
  if (!Open(nullptr, "device", Record) || opened != L"https://www.microsoft.com/devicelogin") return 2;
  if (!Open(nullptr, "microsoft", Record) || opened != L"https://account.microsoft.com/") return 3;
  if (!Open(nullptr, "xbox", Record) || opened != L"https://www.xbox.com/") return 4;
  if (!Open(nullptr, "marketplace", Record) || opened != L"https://dpswxz.com/bedrock") return 5;
  for (const char* page : {"", "clear", "https://example.invalid/", "link?code=TEST", "minecraft://openStore"})
    if (Open(nullptr, page, Record)) return 6;
  if (calls != 5) return 7;
  const char* id = "11111111-1111-1111-1111-111111111111";
  using account_browser::OpenOffer;
  if (!OpenOffer(nullptr, id, false, "zh", Record) ||
      opened != L"https://www.minecraft.net/zh-hans/marketplace/pdp?id=11111111-1111-1111-1111-111111111111") return 10;
  if (!OpenOffer(nullptr, id, true, "ja", Record) ||
      opened != L"minecraft://openStore?showStoreOffer=11111111-1111-1111-1111-111111111111") return 11;
  if (!OpenOffer(nullptr, "", true, "en", Record) ||
      opened != L"minecraft://openStore?openMarketplaceInventory=Owned") return 12;
  if (OpenOffer(nullptr, "11111111-1111-1111-1111-11111111111&", true, "en", Record) ||
      OpenOffer(nullptr, "https://example.invalid/", false, "ja", Record) || calls != 8) return 13;
  if (!OpenOffer(nullptr, "", false, "zh", Record) ||
      opened != L"https://www.minecraft.net/zh-hans/marketplace") return 14;
  if (!OpenOffer(nullptr, id, false, "en", Record) ||
      opened != L"https://www.minecraft.net/en-us/marketplace/pdp?id=11111111-1111-1111-1111-111111111111") return 15;
  if (!OpenOffer(nullptr, id, false, "ja", Record) ||
      opened != L"https://www.minecraft.net/ja-jp/marketplace/pdp?id=11111111-1111-1111-1111-111111111111") return 16;
  if (!OpenOffer(nullptr, "", false, "en", Record) ||
      opened != L"https://www.minecraft.net/en-us/marketplace") return 17;
  if (!OpenOffer(nullptr, "", false, "ja", Record) ||
      opened != L"https://www.minecraft.net/ja-jp/marketplace") return 18;
  if (!OpenOffer(nullptr, "", false, "en/../unexpected", Record) ||
      opened != L"https://www.minecraft.net/zh-hans/marketplace") return 19;
  std::puts("Offer and library routes passed. No external program started.");
  status = 32;
  if (Open(nullptr, "link", Record)) return 8;
  std::puts("All five HTTPS targets and rejected input checks passed.");
  wchar_t handler[1024]{};
  DWORD size = ARRAYSIZE(handler);
  auto result = AssocQueryStringW(ASSOCF_IS_PROTOCOL, ASSOCSTR_EXECUTABLE, L"https", L"open", handler, &size);
  if (FAILED(result) || !*handler) return 9;
  std::puts("Windows has a default HTTPS handler.");
  return 0;
}
