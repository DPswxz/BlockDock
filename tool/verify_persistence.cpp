// 只使用新的临时目录及本地模拟数据。不连接网络，不打开用户数据目录。
#include "../windows/runner/market_bridge.cpp"
#include <windows.h>
#include <fstream>
#include <iostream>
#include <map>

namespace {
const std::string profile = "abcdabcd12341234", other = "abcdabcd12341235";
const std::string client="12345678-1234-1234-1234-123456789abc";
const std::string fakeToken = "synthetic-refresh-value";
const std::string fakeTitle = "synthetic-private-inventory";
const std::map<std::string,std::string> fakeTitles{
    {"zh-CN",fakeTitle},{"en-US","Farm"},{"ja-JP","農場"},{"NEUTRAL","Base"}};
int renewCount = 0, inventoryCount = 0;
bool unauthorized = false, revoked = false, offline = false;
void check(bool condition) { if (!condition) throw std::runtime_error("account persistence check failed"); }

sdk::Result<sdk::InventoryLogin> LoginTest(const sdk::DevicePrompt&,const sdk::Config& cfg,std::stop_token) {
  if (cfg.onRenewal) cfg.onRenewal(fakeToken,3600);
  cfg.onMicrosoftSignedIn();
  return sdk::InventoryLogin{"测试账号",{},std::string(64,'a')};
}
sdk::Result<sdk::InventoryLogin> RenewTest(const std::string& token,const sdk::Config& cfg,std::stop_token) {
  if (revoked) return std::unexpected("reauth");
  if (offline) return std::unexpected("transport");
  check(token==(renewCount==0 ? fakeToken : fakeToken+std::to_string(renewCount)));
  cfg.onRenewal(fakeToken+std::to_string(++renewCount),1800);
  return sdk::InventoryLogin{renewCount==1 ? "游戏昵称" : "",{},std::string(64,'a')};
}
sdk::Result<sdk::Inventory> InventoryTest(const sdk::Session&,std::stop_token,const sdk::Inventory* previous) {
  if (previous) {
    check(previous->purchases.size()==1 && !previous->purchases[0].files.empty());
    check(previous->purchases[0].titles==fakeTitles);
    auto result=*previous;
    result.reusedIds={"demo"};
    return result;
  }
  ++inventoryCount;
  if (unauthorized) { unauthorized=false; return std::unexpected("Minecraft inventory failed (HTTP 401)"); }
  sdk::Purchase test{.id="demo",.packIds={"a","b"},.name=fakeTitle,.type="addon",.listed=true};
  test.titles=fakeTitles;
  test.imageUrl="https://content2.prod.catalog.playfab.com/cover.png?sig=never-save";
  test.identities.push_back({"11111111-1111-1111-1111-111111111111","resourcepack","1.0.22"});
  test.files.push_back({"https://example.invalid/secret.mcaddon?sig=never-save"});
  return sdk::Inventory{0,{test}};
}
Json Run(Bridge& b, const std::string& cmd) {
  auto view = b.Call(cmd,client,"1.26.71");
  for (int attempt=0;attempt<500 && view.at("phase")!="done" && view.at("phase")!="unchanged" && view.at("phase")!="ready" && view.at("phase")!="error";++attempt) {
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
    view=b.Call("state","","");
  }
  check(view.dump().find(fakeToken)==std::string::npos);
  return view;
}
void Tests(const std::filesystem::path& root) {
  const auto file=root/(profile+".dat");
  const auto wrong=root/(other+".dat");
  const MarketApi api{LoginTest,RenewTest,InventoryTest};
  blockdock::AccountVault vault(root);
  {
    Bridge first(vault,api);
    check(first.Call("attach",profile,"").at("phase")=="idle");
    const auto view=Run(first,"remember");
    check(view.at("phase")=="done" && view.at("renewable")==true && view.at("saved")==true);
    check(view.at("cacheScope")==std::string(64,'a'));
    check(view.at("renewIn")<=3300 && view.at("renewIn")>3200);
    check(view.at("purchases").at(0).at("files").size()==1);
    check(view.at("purchases").at(0).at("titles")==Json(fakeTitles));
    check(view.at("purchases").at(0).at("thumbnail").get<std::string>().ends_with("cover.png?sig=never-save"));
    const auto unchanged=Run(first,"check");
    check(unchanged.at("phase")=="unchanged" && !unchanged.contains("purchases") && inventoryCount==1);
    first.Clear();
  }
  check(std::filesystem::exists(file));
  std::ifstream in(file,std::ios::binary);
  std::string bytes((std::istreambuf_iterator<char>(in)),std::istreambuf_iterator<char>());
  in.close();
  check(!bytes.empty() && bytes.find(fakeToken)==std::string::npos && bytes.find(fakeTitle)==std::string::npos);
  check(vault.Read(profile)->cache.dump().find("never-save")==std::string::npos);
  std::cout<<"DPAPI encrypted on disk. No plain token, raw title or cached download URL.\n";
  {
    auto record=vault.Read(profile).value();
    auto& item=record.cache.at("purchases").at(0);
    item.erase("titles");
    check(vault.Save(profile,record));
    const auto legacy=vault.Read(profile)->cache.at("purchases").at(0);
    check(legacy.at("name")==fakeTitle && legacy.at("titles").empty());
    item["titles"]=fakeTitles;
    item["titles"]["privateUrl"]="https://example.invalid/?sig=never-save";
    check(vault.Save(profile,record));
  }
  {
    Bridge second(vault,api);
    auto saved=second.Call("attach",profile,"");
    check(saved.at("phase")=="cached" && saved.at("purchases").at(0).at("name")==fakeTitle);
    check(saved.at("purchases").at(0).at("titles")==Json(fakeTitles));
    check(!saved.contains("cacheScope"));
    check(!saved.at("purchases").at(0).contains("thumbnail"));
    check(!saved.at("purchases").at(0).contains("files") && saved.dump().find(fakeToken)==std::string::npos);
    check(saved.at("purchases").at(0).at("packIdentity").at(0).at("version")=="1.0.22");
    auto fresh=Run(second,"renewSession");
    check(fresh.at("phase")=="ready" && vault.Read(profile)->refresh==fakeToken+"1");
    check(fresh.at("name")=="游戏昵称" && vault.Read(profile)->cache.at("name")=="游戏昵称");
    check(vault.Read(profile)->cache.at("cachedAt")==saved.at("cachedAt"));
    check(!fresh.contains("purchases") && inventoryCount==1);
    check(Run(second,"check").at("phase")=="done" && inventoryCount==2);
    check(Run(second,"check").at("phase")=="unchanged" && inventoryCount==2);
    check(Run(second,"sync").at("phase")=="done" && inventoryCount==3);
    unauthorized=true;
    check(Run(second,"sync").at("phase")=="done" && renewCount==2);
    check(vault.Read(profile)->cache.at("name")=="游戏昵称");
    check(vault.Read(profile)->refresh==fakeToken+"2");
    offline=true;
    check(Run(second,"renew").at("stage")=="renewal");
    check(vault.Read(profile)->refresh==fakeToken+"2" && !vault.Read(profile)->cache.empty());
    offline=false;
    check(second.Call("attach",other,"").at("phase")=="idle");
    check(second.Call("logout","","").at("phase")=="idle" && vault.Read(profile).has_value());
    std::cout<<"Restart, rotation, inventory 401 retry, offline retention and directory isolation passed.\n";
    std::filesystem::copy_file(file,wrong);
    check(second.Call("attach",other,"").at("stage")=="vault");
    check(second.Call("logout","","").at("phase")=="idle");
    check(second.Call("attach",profile,"").at("phase")=="cached");
    revoked=true;
    check(Run(second,"renew").at("stage")=="reauth");
    check(vault.Read(profile)->refresh.empty() && vault.Read(profile)->cache.contains("purchases"));
    check(second.Call("logout","","").at("phase")=="idle" && !vault.Read(profile));
    check(Run(second,"begin").at("saved")==false && !std::filesystem::exists(file));
    check(!vault.Save("../outside",{}));
    std::cout<<"Profile binding, revocation, logout and temporary session passed.\n";
  }
}
}  // namespace
int main() {
  wchar_t base[MAX_PATH]{};
  if (!GetTempPathW(MAX_PATH,base)) return 1;
  const auto dir=std::filesystem::path(base)/("BlockDock-test-"+std::to_string(GetCurrentProcessId())+"-"+std::to_string(GetTickCount64()));
  if (!std::filesystem::create_directory(dir)) return 2;
  try { Tests(dir); } catch (...) { std::cerr<<"Persistence test failed.\n"; return 3; }
  return std::filesystem::remove(dir) ? 0 : 4;
}
