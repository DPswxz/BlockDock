#pragma once
#include <filesystem>
#include <optional>
#include <string>
#include <nlohmann/json.hpp>

namespace blockdock {
namespace fs = std::filesystem;
using Json = nlohmann::json;

struct AccountRecord {
  std::string client, version, refresh;
  // 只缓存已筛选的商品信息，不包含签名 URL。
  Json cache = nullptr;
};

fs::path AccountRoot();
bool ValidScope(const std::string& scope);

class AccountVault {
 public:
  explicit AccountVault(fs::path root = AccountRoot()) : root_(std::move(root)) {}
  // 文件不存在返回空值。读写或解密失败必须提示用户，不退回明文。
  std::optional<AccountRecord> Read(const std::string& scope) const;
  bool Save(const std::string& scope, const AccountRecord& record) const;
  bool Forget(const std::string& scope) const;
 private:
  fs::path root_;
};
}  // namespace blockdock
