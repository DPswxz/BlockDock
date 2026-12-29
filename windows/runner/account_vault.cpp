#include "account_vault.h"
#include <windows.h>
#include <dpapi.h>
#include <shlobj.h>
#include <stdexcept>
#include <vector>
#include <memory>

namespace blockdock {
namespace {
constexpr size_t kLimit = 32 * 1024 * 1024;
struct HandleClose {
  void operator()(void* h) const { if (h && h != INVALID_HANDLE_VALUE) CloseHandle(h); }
};
using Handle = std::unique_ptr<void, HandleClose>;

struct Buffer {
  DATA_BLOB value{};
  ~Buffer() {
    if (value.pbData) {
      SecureZeroMemory(value.pbData, value.cbData);
      LocalFree(value.pbData);
    }
  }
};
struct Plaintext {
  std::string text;
  ~Plaintext() { if (!text.empty()) SecureZeroMemory(text.data(), text.size()); }
};

DATA_BLOB Blob(std::string& value) {
  return {static_cast<DWORD>(value.size()), reinterpret_cast<BYTE*>(value.data())};
}

fs::path FilePath(const fs::path& root, const std::string& scope) {
  if (!ValidScope(scope) || !root.is_absolute()) throw std::runtime_error("vault scope");
  const auto path = root / (scope + ".dat");
  for (const auto& entry : {root.parent_path(), root, path}) {
    const auto attrs = GetFileAttributesW(entry.c_str());
    if (attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_REPARSE_POINT))
      throw std::runtime_error("vault link");
  }
  return path;
}

// 白名单序列化，清单即使新增字段也不会自动将敏感字段保存到本地。
Json CacheOnly(const Json& view) {
  if (view.is_null()) return nullptr;
  const auto& rows = view.at("purchases");
  if (!rows.is_array() || !view.at("name").is_string() || !view.at("cachedAt").is_number_integer())
    throw std::runtime_error("vault format");
  Json purchases = Json::array();
  for (const auto& item : rows) {
    Json row;
    for (auto key : {"id","name","type","creator"}) row[key]=item.at(key).get<std::string>();
    row["titles"]=Json::object();
    if (const auto titles=item.find("titles"); titles!=item.end() && titles->is_object()) {
      for (auto locale : {"zh-CN","en-US","ja-JP","NEUTRAL"}) {
        const auto label=titles->find(locale);
        if (label!=titles->end() && label->is_string() &&
            label->get_ref<const std::string&>().find_first_not_of(" \t\r\n")!=std::string::npos)
          row["titles"][locale]=*label;
      }
    }
    row["packIds"]=item.at("packIds").get<std::vector<std::string>>();
    row["listed"]=item.value("listed",false);
    // 旧版缓存可以没有版本字段，仍不保留附件、链接或下载参数。
    row["packIdentity"]=Json::array();
    if (item.contains("packIdentity") && item["packIdentity"].is_array()) {
      for(const auto& pack:item["packIdentity"]) {
        if(!pack.is_object()) continue;
        row["packIdentity"].push_back({{"uuid",pack.value("uuid","")},{"type",pack.value("type","")},
                                        {"version",pack.value("version","")}});
      }
    }
    purchases.push_back(std::move(row));
  }
  return {{"purchases",std::move(purchases)},{"name",view.at("name")},{"cachedAt",view.at("cachedAt")}};
}
}  // namespace

fs::path AccountRoot() {
  PWSTR dir = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_DEFAULT, nullptr, &dir))) return {};
  auto root = fs::path(dir) / L"BlockDock" / L"Accounts";
  CoTaskMemFree(dir);
  return root;
}
bool ValidScope(const std::string& scope) {
  return scope.size() == 16 && scope.find_first_not_of("0123456789abcdef") == std::string::npos;
}

std::optional<AccountRecord> AccountVault::Read(const std::string& scope) const {
  const auto path = FilePath(root_,scope);
  Handle file(CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                          FILE_FLAG_OPEN_REPARSE_POINT, nullptr));
  if (file.get() == INVALID_HANDLE_VALUE) {
    const auto err = GetLastError();
    if (err == ERROR_FILE_NOT_FOUND || err == ERROR_PATH_NOT_FOUND) return {};
    throw std::runtime_error("vault read");
  }
  LARGE_INTEGER size{};
  if (!GetFileSizeEx(file.get(), &size) || size.QuadPart <= 0 || size.QuadPart > kLimit)
    throw std::runtime_error("vault size");
  std::string encrypted(static_cast<size_t>(size.QuadPart), '\0');
  auto blob = Blob(encrypted);
  DWORD count{};
  if (!ReadFile(file.get(), blob.pbData, blob.cbData, &count, nullptr) || count != blob.cbData)
    throw std::runtime_error("vault read");
  std::string label = "BlockDock/Accounts/1/" + scope;
  auto entropy = Blob(label);
  Buffer plain;
  if (!CryptUnprotectData(&blob,nullptr,&entropy,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&plain.value))
    throw std::runtime_error("vault decrypt");
  auto start = plain.value.pbData;
  const auto data = Json::parse(start,start+plain.value.cbData);
  if (data.at("schema") != 1 || data.at("scope") != scope) throw std::runtime_error("vault binding");
  return AccountRecord{data.at("client").get<std::string>(),data.at("version").get<std::string>(),
                       data.at("refresh").get<std::string>(),CacheOnly(data.at("cache"))};
}

bool AccountVault::Save(const std::string& scope, const AccountRecord& record) const {
  try {
    const auto path = FilePath(root_,scope);
    const auto temp = fs::path(path.wstring() + L".new");
    const auto data = Json{{"schema",1},{"scope",scope},{"client",record.client},{"version",record.version},
                           {"refresh",record.refresh},{"cache",CacheOnly(record.cache)}};
    Plaintext plain{data.dump()};
    if (plain.text.size() > kLimit) return false;
    auto raw = Blob(plain.text);
    std::string label = "BlockDock/Accounts/1/" + scope;
    auto entropy = Blob(label);
    Buffer encrypted;
    // 使用当前 Windows 用户的 DPAPI，禁止交互弹窗，不使用计算机范围的密钥。
    if (!CryptProtectData(&raw,L"BlockDock",&entropy,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&encrypted.value)
        || encrypted.value.cbData > kLimit) return false;
    fs::create_directories(root_);
    FilePath(root_,scope);
    // 程序使用单实例锁。只清理此槽位上次异常退出可能遗留的密文临时文件。
    DeleteFileW(temp.c_str());
    Handle file(CreateFileW(temp.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,
                            FILE_ATTRIBUTE_NORMAL | FILE_FLAG_WRITE_THROUGH,nullptr));
    if (file.get() == INVALID_HANDLE_VALUE) return false;
    DWORD count{};
    const bool ok = WriteFile(file.get(),encrypted.value.pbData,encrypted.value.cbData,&count,nullptr) &&
                    count == encrypted.value.cbData && FlushFileBuffers(file.get());
    file.reset();
    if (ok && MoveFileExW(temp.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return true;
    DeleteFileW(temp.c_str());
  } catch (...) {}
  return false;
}

bool AccountVault::Forget(const std::string& scope) const {
  try {
    const auto path = FilePath(root_,scope);
    const auto remove = [](const fs::path& file) {
      if (DeleteFileW(file.c_str())) return true;
      const auto code = GetLastError();
      return code == ERROR_FILE_NOT_FOUND || code == ERROR_PATH_NOT_FOUND;
    };
    const bool deleted = remove(path);
    return remove(path.wstring() + L".new") && deleted;
  } catch (...) { return false; }
}
}  // namespace blockdock
