#include "market_bridge.h"
#include "account_vault.h"
#include <chrono>
#include <algorithm>
#include "verification_page.h"
#include <charconv>
#include <cstdint>
#include <bedrock-account/login.hpp>
#include <bedrock-account/services.hpp>
#include <nlohmann/json.hpp>
#include <mutex>
#include <optional>
#include <thread>

namespace {
namespace sdk = bedrock::account;
using Json = nlohmann::json;

bool ValidApp(const std::string& id) {
  if (id.size() != 36) return false;
  for (size_t i = 0; i < id.size(); ++i) {
    if (i == 8 || i == 13 || i == 18 || i == 23) {
      if (id[i] != '-') return false;
    } else if (!std::isxdigit(static_cast<unsigned char>(id[i]))) return false;
  }
  return id != "00000000-0000-0000-0000-000000000000";
}

enum class PromptError { address, format };

// 仅提取明确的 HTTP 状态，不将服务原始响应、请求地址或任何凭据带入界面。
std::string HttpStatus(const std::string& detail) {
  auto pos = detail.rfind("(HTTP ");
  if (pos == std::string::npos || pos + 10 != detail.size() || detail.back() != ')') return {};
  const auto status = detail.substr(pos + 6, 3);
  if (status[0] < '1' || status[0] > '5' ||
      status.find_first_not_of("0123456789") != std::string::npos) return {};
  return "（HTTP " + status + "）";
}

std::string LoginError(const std::string& err) {
  if (err=="expired") return "登录代码已过期，请重新登录。";
  if (err=="denied") return "已取消微软授权。";
  if (err=="device") return "微软未签发登录代码。请核对应用 ID、个人微软账户支持和公共客户端流设置。";
  if (err=="transport" || err.find("HTTP 0")!=std::string::npos)
    return "无法连接到服务，请检查网络后重试。";
  if (err=="microsoft") return "微软授权未完成，请检查应用是否支持个人账户设备代码登录。";
  if (err=="protocol") return "服务返回了无法识别的数据，无法确认登录状态。";
  return "未取得有效的基岩版会话。请核对游戏版本和应用的 Minecraft 服务权限。";
}

// 服务错误原文留在原生层。仅向界面传递固定阶段名、数值错误码和本地文案。
Json LoginFailure(const std::string& err) {
  const auto http = HttpStatus(err);
  const bool network = err.ends_with("(HTTP 0)");
  std::string stage, message;
  if (err.starts_with("Xbox user")) {
    stage = "user";
    message = "微软已授权。请用同一个微软账号在 Xbox 官网核对玩家资料，再重新登录。";
  } else if (err.starts_with("Xbox XSTS")) {
    stage = "xsts";
    message = "Xbox 未签发用于 PlayFab 的授权。请检查 Xbox 账号状态和应用访问该服务的权限。";
  } else if (err.starts_with("Minecraft discovery") || err.starts_with("Untrusted Minecraft") ||
             err.starts_with("Unexpected Minecraft")) {
    stage = "discovery";
    message = "未能确认基岩版服务地址。请核对游戏版本或稍后重试。";
  } else if (err.find("PlayFab")!=std::string::npos) {
    stage = "playfab";
    message = "未取得 PlayFab 会话。请确认此 Xbox 账号已在基岩版中使用过，并检查应用授权。";
  } else if (err.find("Minecraft")!=std::string::npos) {
    stage = "bedrock";
    message = "无法建立基岩版会话。请核对游戏版本和应用的 Minecraft 服务权限。";
  } else {
    message = LoginError(err);
  }
  if (network) message = "连接超时或网络不可用，请检查网络后重试。";
  else if (err.ends_with(" protocol")) message = "服务返回的数据格式无法识别，请稍后重试。";
  else if (err.ends_with("(HTTP 429)")) message = "请求过于频繁，请稍后再试。";
  else if (err.find("(HTTP 5")!=std::string::npos) message = "服务暂时不可用，请稍后再试。";
  Json out{{"phase","error"},{"stage",stage},{"message",message + http}};
  if (stage=="user" || stage=="xsts") {
    const auto marker = err.find(" XErr ");
    if (marker!=std::string::npos) {
      auto begin = err.data() + marker + 6;
      auto end = err.data()+err.size();
      std::uint32_t value{};
      const auto parsed = std::from_chars(begin,end,value);
      if (parsed.ec==std::errc{} && parsed.ptr < end && *parsed.ptr==' ') out["xerr"]=value;
    }
  }
  return out;
}

Json InventoryView(const sdk::Inventory& items, const std::string& name) {
  Json offers = Json::array();
  for (const auto& item : items.purchases) {
    Json files = Json::array();
    for (const auto& file : item.files) {
      files.push_back({{"url",file.url},{"type",file.type},{"min",file.minVersion},{"max",file.maxVersion},{"optimizedFor",file.optimizedFor},{"contentId",file.contentId}});
    }
    Json identities = Json::array();
    for(const auto& pack:item.identities) {
      identities.push_back({{"uuid",pack.uuid},{"version",pack.version},{"type",pack.type}});
    }
    offers.push_back({{"id",item.id},{"packIds",item.packIds},{"name",item.name},{"titles",item.titles},
                      {"packIdentity",std::move(identities)},{"contentCount",item.contentCount},
                      {"creator",item.creator},{"type",item.type},{"listed",item.listed},
                      {"thumbnail",item.imageUrl},{"files",std::move(files)}});
  }
  return {{"phase","done"},{"name",name},{"purchases",std::move(offers)}};
}

using Clock = std::chrono::steady_clock;
bool ValidVersion(const std::string& version) {
  return !version.empty() && version.size()<=26 && version.find_first_not_of("0123456789.")==std::string::npos;
}

struct MarketApi {
  decltype(&sdk::signInForInventory) login = sdk::signInForInventory;
  decltype(&sdk::renewInventory) renew = sdk::renewInventory;
  decltype(&sdk::inventory) inventory = sdk::inventory;
};

// 窗口线程串行提交操作。切换目录、退出和重登都会先停止原工作线程。
class Bridge {
  blockdock::AccountVault vault_;
  MarketApi api_;
  std::string scope_;
  blockdock::AccountRecord account_;
  std::mutex guard_;
  Json snapshot_{{"phase","idle"}};
  std::optional<sdk::Session> session_;
  // 仅允许复用当前目录、当前玩家在线取得的资料，缓存中的离线记录没有下载地址。
  std::optional<sdk::Inventory> live_;
  std::string name_, cacheScope_;
  bool remember_ = false;
  bool saved_ = false;
  std::string warning_;
  Clock::time_point refreshAt_{};
  std::jthread worker_;

  void Publish(std::stop_token stop, Json next) {
    std::lock_guard lock(guard_);
    if (stop.stop_requested()) return;
    next["renewable"] = !account_.refresh.empty();
    next["saved"] = saved_;
    next["notice"] = warning_;
    if (!account_.refresh.empty()) {
      auto remaining = std::chrono::duration_cast<std::chrono::seconds>(refreshAt_ - Clock::now()).count();
      next["renewIn"] = (std::max)(1LL,static_cast<long long>(remaining));
    }
    snapshot_=std::move(next);
  }

  void Persist() {
    if (!remember_) return;
    saved_ = vault_.Save(scope_,account_);
    warning_ = saved_ ? "" : "无法保存加密数据，请检查本机目录权限。";
    if (saved_ && account_.refresh.empty())
      warning_="本次未取得续期授权。已保存清单，下次需重新登录。";
  }

  void Fetch(std::stop_token stop, bool retry, bool compare = false) {
    if (!session_) {
      if (retry && !account_.refresh.empty()) return Login(stop,true);
      Publish(stop,{{"phase","error"},{"message","请先登录微软账户。"}});
      return;
    }
    Publish(stop,{{"phase",compare ? "checking" : "inventory"},{"name",name_}});
    const auto* previous = compare && live_ ? &*live_ : nullptr;
    auto inventory = api_.inventory(*session_,stop,previous);
    if (stop.stop_requested()) return;
    if (!inventory) {
      const bool unauthorized = inventory.error().ends_with("(HTTP 401)");
      if (retry && unauthorized && !account_.refresh.empty()) return Login(stop,true);
      Publish(stop,{{"phase","error"},{"stage","inventory"},{"name",name_},{"connected",true},
        {"limited",inventory.error().ends_with("(HTTP 429)")},
        {"message","未能同步库，请检查网络或稍后重试。" + HttpStatus(inventory.error())}});
      return;
    }
    if (previous && inventory->reusedIds.size() == previous->purchases.size() &&
        inventory->reusedIds.size() == inventory->purchases.size()) {
      Publish(stop,{{"phase","unchanged"}});
      return;
    }
    auto view = InventoryView(*inventory,name_);
    view["cachedAt"]=std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
    if (remember_) {
      auto cache = view;
      for (auto& item : cache["purchases"]) {
        item.erase("files");
        item.erase("thumbnail");  // 封面也可能含临时签名，只在本次在线会话中传递。
      }
      account_.cache = std::move(cache);
      Persist();
    }
    if (previous) view["reused"] = std::move(inventory->reusedIds);
    live_ = std::move(*inventory);
    view["cacheScope"] = cacheScope_;
    Publish(stop,std::move(view));
  }

  void Login(std::stop_token stop, bool renew, bool sessionOnly = false) {
    session_.reset();
    sdk::Config config{};
    config.clientId=account_.client;
    config.gameVersion=account_.version;
    config.consumerDeviceCode=true;
    if (remember_) {
      config.onRenewal=[this](const std::string& token,int lifetime) {
        account_.refresh=token;
        // 在到期前五分钟续期。短令牌保留约五分之一的时长作为余量。
        const int margin=(std::min)(300,(std::max)(1,lifetime/5));
        refreshAt_=Clock::now()+std::chrono::seconds((std::max)(1,lifetime-margin));
        Persist();
      };
    }
    if (!renew) config.onMicrosoftSignedIn=[this,stop] {
      if ((!remember_ || !saved_) && !scope_.empty() && !vault_.Forget(scope_))
        warning_="旧登录记录未能清除，请退出账号后重试。";
      Publish(stop,{{"phase","xbox"}});
    };
    auto prompt=[this,stop](std::string url,std::string code) {
      const auto* page = verification::Page(url);
      if (!page) throw PromptError::address;
      if (!verification::ValidCode(code)) throw PromptError::format;
      Publish(stop,{{"phase","prompt"},{"page",page},{"code",code}});
    };
    auto result=renew ? api_.renew(account_.refresh,config,stop) : api_.login(prompt,config,stop);
    if (stop.stop_requested()) return;
    if (!result) {
      const auto& err=result.error();
      if (renew && err=="reauth") {
        account_.refresh.clear();
        Persist();
        if (!saved_ && !scope_.empty()) vault_.Forget(scope_);
        Publish(stop,{{"phase","error"},{"stage","reauth"},
          {"message","微软要求重新验证，请重新登录。"}});
      } else if (renew && (err=="renewal" || err=="transport")) {
        Publish(stop,{{"phase","error"},{"stage","renewal"},{"message","未能连接微软服务，将自动重试。"}});
      } else {
        Publish(stop,LoginFailure(err));
      }
      return;
    }
    // 续期偶发未返回昵称时，只沿用当前登录记录中的名称。主动登录前已清空旧记录。
    name_=std::move(result->displayName);
    const bool sameAccount = cacheScope_.empty() || cacheScope_ == result->cacheScope;
    if (name_.empty() && renew && sameAccount && account_.cache.is_object())
      name_=account_.cache.value("name",std::string{});
    if (name_.empty()) name_="Xbox 玩家";
    if (cacheScope_ != result->cacheScope || result->cacheScope.empty()) live_.reset();
    cacheScope_=std::move(result->cacheScope);
    session_=std::move(result->session);
    // 单独更新密文中的游戏昵称，保留商品清单和上次同步时间。
    if (sessionOnly) {
      if (sameAccount && remember_ && account_.cache.is_object() &&
          name_!="Xbox 玩家" && account_.cache.value("name",std::string{})!=name_) {
        account_.cache["name"]=name_;
        Persist();
      }
      Publish(stop,{{"phase","ready"},{"name",name_}});
      return;
    }
    Fetch(stop,false);
  }

  Json Attach(const std::string& scope) {
    Clear();
    scope_.clear();
    if (!blockdock::ValidScope(scope)) return {{"phase","error"},{"message","游戏目录标识无效。"}};
    scope_=scope;
    try {
      auto data=vault_.Read(scope);
      if (!data) return snapshot_;
      if (!ValidApp(data->client) || !ValidVersion(data->version)) throw std::runtime_error("record");
      account_=std::move(*data);
      saved_=remember_=true;
      snapshot_=account_.cache.is_object() ? account_.cache : Json::object();
      snapshot_["phase"]="cached";
      snapshot_["appId"]=account_.client;
      snapshot_["version"]=account_.version;
      snapshot_["renewable"]=!account_.refresh.empty();
      snapshot_["saved"]=true;
      return snapshot_;
    } catch (...) {
      return {{"phase","error"},{"stage","vault"},{"message","无法读取本机加密记录，请使用原 Windows 用户或重新登录。"}};
    }
  }

 public:
  explicit Bridge(blockdock::AccountVault vault = blockdock::AccountVault{}, MarketApi api = {})
    : vault_(std::move(vault)), api_(api) {}
  void StopWorker() {
    if (worker_.joinable()) {
      worker_.request_stop();
      worker_.join();
    }
  }
  // 关闭程序或切换目录只结束内存会话，只有主动退出才删除当前目录的密文。
  void Clear() {
    StopWorker();
    session_.reset();
    live_.reset();
    cacheScope_.clear();
    name_.clear();
    warning_.clear();
    remember_=saved_=false;
    account_={};
    std::lock_guard lock(guard_);
    snapshot_={{"phase","idle"}};
  }
  Json Call(const std::string& command,const std::string& client,const std::string& version) {
    if (command=="attach") return Attach(client);
    if (command=="cancel") { Clear(); return snapshot_; }
    if (command=="logout") {
      Clear();
      if (!scope_.empty() && !vault_.Forget(scope_))
        return {{"phase","error"},{"stage","vault"},{"message","无法移除本机加密记录，请检查目录权限并重试。"}};
    } else if (command=="begin" || command=="remember" || command=="sync" || command=="check" || command=="renew" || command=="renewSession") {
      const bool login=command=="begin" || command=="remember";
      const bool sessionOnly=command=="renewSession";
      const bool renew=command=="renew" || sessionOnly;
      if (login && (!ValidApp(client) || !ValidVersion(version)))
        return {{"phase","error"},{"message","请填写方块仓的公开应用 ID 和有效游戏版本。"}};
      if (login) {
        Clear();
        remember_ = command=="remember";
        if (remember_ && scope_.empty()) return {{"phase","error"},{"message","请先关联本机账号目录。"}};
        account_.client=client;
        account_.version=version;
      } else {
        StopWorker();
        if (renew && account_.refresh.empty())
          return {{"phase","error"},{"stage","reauth"},{"message","请重新登录微软账户。"}};
      }
      const bool compare=command=="check";
      snapshot_={{"phase", login ? "starting" : renew ? "renewing" : compare ? "checking" : "inventory"}};
      worker_=std::jthread([this,login,renew,sessionOnly,compare](std::stop_token stop) {
        try {
          if (login || renew) Login(stop,renew,sessionOnly); else Fetch(stop,true,compare);
        } catch (PromptError issue) {
          Publish(stop,{{"phase","error"},{"message",issue == PromptError::address
            ? "微软返回了未识别的验证地址。方块仓已停止登录，请更新程序或报告此问题。"
            : "微软返回的登录代码格式无法识别。请重新请求代码。"}});
        } catch (...) {
          Publish(stop,{{"phase","error"},{"message",renew ? "自动续期时出现异常，请稍后重试。" : "账户操作未完成，请稍后重试。"}});
        }
      });
    } else if (command!="state") {
      return {{"phase","error"},{"message","未知账户操作。"}};
    }
    std::lock_guard lock(guard_);
    return snapshot_;
  }
};
Bridge& Service() {
  static Bridge instance;
  return instance;
}
}  // namespace

std::string MarketplaceCall(const std::string& command,const std::string& client,
                            const std::string& game_version) {
  try {
    return Service().Call(command,client,game_version).dump(-1,' ',false,Json::error_handler_t::replace);
  } catch (...) {
    return R"({"phase":"error","message":"账户操作失败，请重新登录。"})";
  }
}
void StopMarketplace() {
  Service().Clear();
}

