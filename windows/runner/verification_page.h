#pragma once
#include <string_view>

// 微软个人账户和组织账户可能返回不同的设备验证页面。
// 仅向 Flutter 传递固定页面名，不接受任意地址、跳转参数或非 HTTPS 地址。
namespace verification {
inline constexpr wchar_t kLink[] = L"https://www.microsoft.com/link";
inline constexpr wchar_t kDevice[] = L"https://www.microsoft.com/devicelogin";

inline constexpr const char* Page(std::string_view url) {
  if (!url.empty() && url.back() == '/') url.remove_suffix(1);
  if (url == "https://www.microsoft.com/link" ||
      url == "https://microsoft.com/link") return "link";
  if (url == "https://www.microsoft.com/devicelogin" ||
      url == "https://microsoft.com/devicelogin") return "device";
  return nullptr;
}

inline constexpr const wchar_t* Target(std::string_view page) {
  if (page == "link") return kLink;
  if (page == "device") return kDevice;
  return nullptr;
}

inline constexpr bool ValidCode(std::string_view code) {
  return !code.empty() && code.size() <= 20 &&
         code.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-")
             == std::string_view::npos;
}
}  // namespace verification

