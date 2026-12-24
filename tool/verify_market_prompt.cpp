// 离线检查微软验证网址。显式传入 --live 后，才使用环境变量里的公开应用 ID
// 验证方块仓登录入口。收到提示即取消，不输出代码、授权数据或原始响应。
#include "../windows/runner/market_bridge.h"
#include "../windows/runner/verification_page.h"
#include <windows.h>
#include <nlohmann/json.hpp>
#include <chrono>
#include <cstdio>
#include <string>
#include <thread>

using namespace std::chrono_literals;
using Json = nlohmann::json;

static_assert(verification::Target(verification::Page("https://www.microsoft.com/link")) == verification::kLink);
static_assert(verification::Target(verification::Page("https://microsoft.com/link/")) == verification::kLink);
static_assert(verification::Target(verification::Page("https://www.microsoft.com/devicelogin/")) == verification::kDevice);
static_assert(verification::Target(verification::Page("https://microsoft.com/devicelogin")) == verification::kDevice);
static_assert(!verification::Page("https://www.microsoft.com.invalid/link"));
static_assert(!verification::Page("https://www.microsoft.com@invalid.example/link"));
static_assert(!verification::Page("https://www.microsoft.com/link?redirect=invalid"));
static_assert(!verification::Page("https://www.microsoft.com/link//"));
static_assert(!verification::Page("http://www.microsoft.com/link"));
static_assert(!verification::Target("https://www.microsoft.com/link"));
static_assert(verification::ValidCode("LOCAL-TEST1"));
static_assert(!verification::ValidCode("bad\ncode"));
static_assert(!verification::ValidCode(""));
static_assert(!verification::ValidCode("123456789012345678901"));

int main(int argc, char** argv) {
  std::puts("Local verification page checks passed.");
  if (argc == 1) return 0;
  if (argc != 2 || std::string_view(argv[1]) != "--live") return 1;
  char client[37]{};
  if (GetEnvironmentVariableA("BLOCKDOCK_CLIENT_ID", client, sizeof(client)) != 36) return 2;
  try {
    auto state = Json::parse(MarketplaceCall("begin", client, "1.26.71"));
    const auto deadline = std::chrono::steady_clock::now() + 35s;
    while (state.value("phase", "") == "starting" && std::chrono::steady_clock::now() < deadline) {
      std::this_thread::sleep_for(25ms);
      state = Json::parse(MarketplaceCall("state", "", ""));
    }
    StopMarketplace();
    if (state.value("phase", "") != "prompt") {
      std::puts("No prompt received.");
      return 3;
    }
    const auto page = state.value("page", "");
    if (!verification::Target(page) || !verification::ValidCode(state.value("code", ""))) return 4;
    const auto idle = Json::parse(MarketplaceCall("state", "", ""));
    if (idle != Json{{"phase", "idle"}}) return 5;
    std::puts(page == "link" ? "Prompt OK: microsoft.com/link" : "Prompt OK: microsoft.com/devicelogin");
    std::puts("Request cancelled. State reset.");
    return 0;
  } catch (...) {
    StopMarketplace();
    return 6;
  }
}
