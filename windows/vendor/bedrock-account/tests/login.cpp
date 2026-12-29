#include "../src/internal.hpp"

#include <Windows.h>
#include <bcrypt.h>

#include <stdexcept>

namespace {
    void check(bool valid) {
        if (!valid)
            throw std::runtime_error("login contract failed");
    }
}

int main() {
    using namespace bedrock::account;
    BCRYPT_KEY_HANDLE key = nullptr;
    check(BCryptGenerateKeyPair(BCRYPT_ECDSA_P384_ALG_HANDLE, &key, 384, 0) >= 0);
    check(BCryptFinalizeKeyPair(key, 0) >= 0);

    const auto publicKey = detail::exportPublicKey(key);
    check(detail::decode(publicKey).size() == 120);

    const auto header = detail::encode(R"({"x5u":"issuer"})", true);
    const auto identity = detail::encode(R"({"xname":"Player","xid":"2535400000000000","mid":"PLAYFAB"})", true);
    const auto multiplayer = "e30." + identity + ".sig";
    const auto sealed = detail::seal(key, publicKey, {multiplayer, {header + ".e30.sig"}}, R"({"a":1})");
    check(sealed && sealed->multiplayer == multiplayer);
    check(sealed->account.name == "Player" && sealed->account.xuid == "2535400000000000");
    check(sealed->account.uuid == "174319cc-f69f-30d8-a279-6ace57f2011e");
    check(sealed->account.playFabId == "PLAYFAB");

    const auto chain = detail::Json::parse(sealed->certificate).at("chain");
    check(chain.size() == 2 && chain.at(1) == header + ".e30.sig");
    const auto certificate = chain.at(0).get<std::string>();
    const auto claimsStart = certificate.find('.') + 1;
    const auto claims = certificate.substr(claimsStart, certificate.rfind('.') - claimsStart);
    check(detail::Json::parse(detail::decode(claims)).at("identityPublicKey") == "issuer");

    const auto split = sealed->clientDataJwt.rfind('.');
    auto signedInput = sealed->clientDataJwt.substr(0, split);
    auto signature = detail::decode(sealed->clientDataJwt.substr(split + 1));
    check(signedInput.ends_with("." + detail::encode(R"({"a":1})", true)));

    UCHAR digest[48]{};
    check(BCryptHash(BCRYPT_SHA384_ALG_HANDLE, nullptr, 0, reinterpret_cast<PUCHAR>(signedInput.data()),
                     static_cast<ULONG>(signedInput.size()), digest, sizeof(digest))
          >= 0);
    check(BCryptVerifySignature(key, nullptr, digest, sizeof(digest), reinterpret_cast<PUCHAR>(signature.data()),
                                static_cast<ULONG>(signature.size()), 0)
          >= 0);

    const auto bytes = std::string("\xfb\xff\0\x01", 4);
    check(detail::encode(bytes) == "+/8AAQ==");
    check(detail::encode(bytes, true) == "-_8AAQ");
    check(detail::decode("-_8AAQ") == bytes);

    auto config = makeConfig();
    config.gameVersion = "1.26.70";
    check(config.clientId == "0000000048183522" && config.deviceType == "Android");
    check(makeConfig(Platform::PlayStation).clientId == "000000004827c78e");

    check(detail::sendHttps({"http://example.invalid", {}, {}, {}}, {}).status == 0);

    unsigned requests = 0;
    unsigned prompts = 0;
    std::stop_source source;
    const DevicePrompt prompt = [&](std::string url, std::string code) {
        check(url == "https://example.invalid");
        check(code == "DISPLAY");
        ++prompts;
    };
    const detail::Transport send = [&](const detail::Request& request, std::stop_token) -> detail::Response {
        ++requests;
        if (requests == 1) {
            check(request.url == "https://login.live.com/oauth20_connect.srf");
            check(request.body.contains("&response_type=device_code"));
            check(request.body.starts_with("client_id=0000000048183522&"));
            return {200,
                    R"({"user_code":"DISPLAY","verification_uri":"https://example.invalid","device_code":"a+b=","interval":1})"};
        }

        check(request.url == "https://login.live.com/oauth20_token.srf");
        check(request.body.contains("device_code=a%2Bb%3D"));
        return {400, R"({"error":"access_denied","error_description":"private"})"};
    };

    // 方块仓扩展。仅人工构造的响应，测试不会发起联网授权。
    auto consumer = Config{};
    consumer.clientId = "11111111-1111-1111-1111-111111111111";
    consumer.deviceType = "Win32";
    consumer.deviceVersion = "10.0";
    consumer.gameVersion = "1.26.71";
    consumer.consumerDeviceCode = true;
    bool hasPrompt = false;
    unsigned steps = 0;
    consumer.onMicrosoftSignedIn = [&] { check(false); };
    const detail::Transport refusal = [&](const detail::Request& req, std::stop_token) -> detail::Response {
        if (++steps == 1) {
            check(req.url == "https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode");
            check(req.body == "client_id=" + consumer.clientId + "&scope=XboxLive.signin");
            return {200, R"({"user_code":"LOCALTEST","verification_uri":"https://www.microsoft.com/devicelogin","device_code":"fixture","interval":1})"};
        }
        check(req.url == "https://login.microsoftonline.com/consumers/oauth2/v2.0/token");
        check(req.body.ends_with("&device_code=fixture"));
        return {400, R"({"error":"authorization_declined"})"};
    };
    const auto testResult = detail::authenticate(refusal, [&](auto uri,auto code) {
        check(uri == "https://www.microsoft.com/devicelogin" && code == "LOCALTEST");
        hasPrompt=true;
    },key,"{}",consumer,{});
    check(hasPrompt && steps==2 && !testResult && testResult.error()=="denied");

    // 模拟真实的个人账户设备授权、Xbox 用户验证、独立 XSTS、PlayFab、基岩版会话和权益查询。
    // 任何意外的游戏设备、Realms、联机或账号创建请求都会使测试失败。
    auto marketConfig = consumer;
    unsigned microsoftCount = 0;
    std::string rotated;
    int ttl = 0;
    marketConfig.onRenewal = [&](const std::string& value,int expires) { rotated=value; ttl=expires; };
    marketConfig.onMicrosoftSignedIn = [&] { ++microsoftCount; };
    unsigned marketStep = 0;
    const detail::Transport readOnly = [&](const detail::Request& req, std::stop_token) -> detail::Response {
        using Json = detail::Json;
        switch (++marketStep) {
          case 1:
            check(req.url.ends_with("/devicecode"));
            check(req.body.ends_with("&scope=XboxLive.signin%20offline_access"));
            return {200, R"({"user_code":"LOCALTEST","verification_uri":"https://www.microsoft.com/link","device_code":"test","interval":1})"};
          case 2:
            check(req.url.ends_with("/token"));
            return {200, R"({"access_token":"testValue","refresh_token":"fixture+1","expires_in":3600})"};
          case 3: {
            check(microsoftCount == 1);
            check(req.url=="https://user.auth.xboxlive.com/user/authenticate");
            check(req.contentType=="application/json");
            const auto payload = Json::parse(req.body);
            check(payload.at("Properties").at("RpsTicket")=="d=testValue");
            check(payload.at("Properties").at("AuthMethod")=="RPS");
            return {200, R"({"Token":"testUser"})"};
          }
          case 4: {
            check(req.url=="https://xsts.auth.xboxlive.com/xsts/authorize");
            const auto payload = Json::parse(req.body);
            check(payload.at("Properties")==Json{{"UserTokens",Json::array({"testUser"})},{"SandboxId","RETAIL"}});
            check(payload.at("RelyingParty")=="https://b980a380.minecraft.playfabapi.com/");
            return {200, R"({"Token":"testXSTS","DisplayClaims":{"xui":[{"uhs":"testHash","gt":"玩家"}]}})"};
          }
          case 5:
            check(req.url.ends_with("/discovery/MinecraftPE/builds/1.26.71"));
            return {200, R"({"result":{"serviceEnvironments":{"auth":{"prod":{"serviceUri":"https://authorization.franchise.minecraft-services.net","issuer":"https://authorization.franchise.minecraft-services.net/","playfabTitleId":"20CA2"}}}}})"};
          case 6: {
            check(req.url=="https://20ca2.playfabapi.com/Client/LoginWithXbox");
            const auto payload = Json::parse(req.body);
            check(payload.at("CreateAccount")==false);
            check(payload.at("XboxToken")=="XBL3.0 x=testHash;testXSTS");
            return {200, R"({"data":{"SessionTicket":"testTicket","EntityToken":null,"PlayFabId":"SimulatedPlayer01"}})"};
          }
          case 7:
            check(req.url.ends_with("/api/v1.0/session/start"));
            check(Json::parse(req.body).at("user").at("token")=="testTicket");
            return {200, R"({"result":{"authorizationHeader":"MCToken testSession"}})"};
          case 8:
            check(req.url.ends_with("/inventory?includeReceipt=false"));
            check(req.headers.back().second=="MCToken testSession");
            return {200, R"({"result":{"inventory":{"entitlements":[{"offerIds":["addon1"],"packId":"pack1"}]}}})"};
          default: throw std::runtime_error("意外的服务请求");
        }
    };
    const auto marketLogin = detail::signInForInventory(readOnly, [](auto url, auto code) {
        check(url == "https://www.microsoft.com/link" && code == "LOCALTEST");
    },marketConfig,{});
    check(marketLogin && marketLogin->displayName == "玩家" && marketStep == 7);
    check(marketLogin->cacheScope.size()==64 && marketLogin->cacheScope.find("Simulated")==std::string::npos);
    check(marketLogin->session.realms.empty() && marketLogin->session.xbox.empty());
    const auto owned = detail::inventory(readOnly,marketLogin->session,{});
    check(owned && marketStep == 8 && owned->purchases.size()==1 && owned->purchases[0].id=="addon1");

    check(rotated == "fixture+1" && ttl == 3600);
    // 续期不得调用设备验证或联机登录。更新令牌即使随后服务出错也必须通知调用方。
    unsigned renewStep = 0;
    const detail::Transport refreshCall = [&](const detail::Request& req, std::stop_token st) -> detail::Response {
        if (++renewStep == 1) {
            check(req.url=="https://login.microsoftonline.com/consumers/oauth2/v2.0/token");
            check(req.body=="client_id="+consumer.clientId+"&grant_type=refresh_token&refresh_token=fixture%2B1");
            return {200,R"({"access_token":"testValue","refresh_token":"fixture2","expires_in":1800})"};
        }
        return readOnly(req, st);
    };
    microsoftCount=0;
    marketStep=2;
    const auto renewed = detail::renewInventory(refreshCall, "fixture+1", marketConfig, {});
    check(renewed && renewStep==6 && marketStep==7 && rotated=="fixture2" && ttl==1800);
    const detail::Transport noNew = [](const detail::Request& req,std::stop_token) -> detail::Response {
        if (req.url.ends_with("/token")) return {200,R"({"access_token":"testValue"})"};
        return {503,{}};
    };
    check(!detail::renewInventory(noNew,"fixture3",marketConfig,{}));
    check(rotated=="fixture3");
    const detail::Transport invalidGrant=[](const detail::Request&,std::stop_token)->detail::Response {
        return {400,R"({"error":"invalid_grant","error_description":"do-not-show"})"};
    };
    check(detail::renewInventory(invalidGrant,"fixture3",marketConfig,{}).error()=="reauth");
    check(detail::renewInventory(invalidGrant,"",marketConfig,{}).error()=="arguments");
    std::string exampleName;
    // 不访问真实账户。优先读取现有授权中的玩家代号，不能误用微软账户姓名或另一服务的令牌。
    auto nickname = [&](const std::string& direct, const std::string& xbox,
                        unsigned profileStatus, unsigned expectedCalls, const std::string& expected) {
        unsigned count=0;
        exampleName="previous";
        const auto granted=detail::inventoryAuthorization([&](const detail::Request& req,std::stop_token) -> detail::Response {
            switch (++count) {
              case 1: return {200,R"({"Token":"user"})"};
              case 2: return {200,direct};
              case 3:
                check(req.url=="https://xsts.auth.xboxlive.com/xsts/authorize");
                check(detail::Json::parse(req.body).at("RelyingParty")=="http://xboxlive.com");
                return {xbox.empty() ? 403u : 200u,xbox};
              case 4:
                check(req.url=="https://profile.xboxlive.com/users/me/profile/settings?settings=Gamertag");
                check(req.body.empty() && req.headers.at(1).second=="XBL3.0 x=xboxHash;xboxGrant");
                return {profileStatus,R"({"profileUsers":[{"settings":[{"id":"GameDisplayName","value":"private"},{"id":"Gamertag","value":"Bedrock89"}]}]})"};
              default: throw std::runtime_error("unexpected");
            }
        }, "test", exampleName, {});
        check(granted && *granted=="XBL3.0 x=storeHash;storeGrant");
        check(count==expectedCalls && exampleName==expected);
    };
    const std::string noTag=R"({"Token":"storeGrant","DisplayClaims":{"xui":[{"uhs":"storeHash","xid":"12345","name":"private"}]}})";
    const std::string profileGrant=R"({"Token":"xboxGrant","DisplayClaims":{"xui":[{"uhs":"xboxHash"}]}})";
    nickname(R"({"Token":"storeGrant","DisplayClaims":{"xui":[{"uhs":"storeHash","gtg":"Mine42","gt":"classic"}]}})", "", 0, 2, "Mine42");
    nickname(noTag,R"({"Token":"xboxGrant","DisplayClaims":{"xui":[{"uhs":"xboxHash","gtg":"岩石#1234"}]}})",0,3,"岩石#1234");
    nickname(noTag,profileGrant,200,4,"Bedrock89");
    nickname(noTag,profileGrant,503,4,"");
    nickname(noTag,"",0,3,"");

    auto rejected = [&](unsigned failAt, std::string body) {
        unsigned step = 0;
        return detail::inventoryAuthorization([&](const detail::Request&, std::stop_token) -> detail::Response {
            if (++step==failAt) return {401,body};
            return {200,R"({"Token":"user"})"};
        }, "test", exampleName, {});
    };
    check(rejected(1,R"({"XErr":2148916233,"Message":"private"})").error()=="Xbox user XErr 2148916233 (HTTP 401)");
    check(rejected(2,R"({"XErr":"2148916238","Redirect":"private"})").error()=="Xbox XSTS XErr 2148916238 (HTTP 401)");
    check(rejected(2,R"({"XErr":"not a number"})").error()=="Xbox XSTS (HTTP 401)");
    check(rejected(2,"unexpected server data").error()=="Xbox XSTS (HTTP 401)");
    check(rejected(1,R"({"XErr":4294967296})").error()=="Xbox user (HTTP 401)");

    auto denied = detail::authenticate(send, prompt, key, "{}", config, {});
    check(!denied && denied.error() == "denied");
    check(requests == 2 && prompts == 1);

    source.request_stop();
    auto cancelled = detail::authenticate(send, prompt, key, "{}", config, source.get_token());
    check(!cancelled && cancelled.error() == "cancelled");
    check(requests == 2 && prompts == 1);

    const detail::Transport malformed = [](const detail::Request&, std::stop_token) -> detail::Response {
        return {200, "invalid"};
    };
    auto invalid = detail::authenticate(malformed, prompt, key, "{}", config, {});
    check(!invalid && invalid.error() == "protocol");
    check(prompts == 1);

    auto unsafe = config;
    unsafe.gameVersion = "../1";
    auto unversioned = detail::authenticate(send, prompt, key, "{}", unsafe, {});
    check(!unversioned && unversioned.error() == "version");
    check(requests == 2);

    unsigned renewals = 0;
    const detail::Transport revoked = [&](const detail::Request& request, std::stop_token) -> detail::Response {
        ++renewals;
        check(request.url == "https://login.live.com/oauth20_token.srf");
        check(request.body.ends_with("&grant_type=refresh_token&refresh_token=a%2Bb"));
        return {400, R"({"error":"invalid_grant"})"};
    };
    check(detail::refresh(revoked, "a+b", key, "{}", config, {}).error() == "expired");
    check(detail::refresh(revoked, "", key, "{}", config, {}).error() == "arguments");
    check(renewals == 1);

    std::string verifierHash;
    std::string answerCode = "a%2Bb";
    const SignInWindow window = [&](std::string url, std::string redirect, std::stop_token) -> Result<std::string> {
        check(url.starts_with("https://login.live.com/oauth20_authorize.srf?client_id=0000000048183522&"));
        check(redirect == "ms-xal-0000000048183522://auth");
        const auto state =
                url.substr(url.find("&state=") + 7, url.find("&code_challenge_method") - url.find("&state=") - 7);
        verifierHash = url.substr(url.rfind('=') + 1);
        return redirect + "?code=" + answerCode + "&state=" + state;
    };
    const detail::Transport redeemed = [&](const detail::Request& request, std::stop_token) -> detail::Response {
        check(request.url == "https://login.live.com/oauth20_token.srf");
        check(request.body.contains("&grant_type=authorization_code&code=a%2Bb&"));
        auto verifier = detail::decode(request.body.substr(request.body.rfind('=') + 1));
        check(verifier.size() == 32 && verifierHash.size() >= 43);
        return {400, "{}"};
    };
    check(detail::authenticateWithWindow(redeemed, window, key, "{}", config, {}).error() == "microsoft");
    const SignInWindow forged = [](std::string, std::string redirect, std::stop_token) -> Result<std::string> {
        return redirect + "?code=stolen&state=other";
    };
    check(detail::authenticateWithWindow(redeemed, forged, key, "{}", config, {}).error() == "protocol");
    const SignInWindow closed = [](std::string, std::string, std::stop_token) -> Result<std::string> {
        return std::unexpected("cancelled");
    };
    check(detail::authenticateWithWindow(redeemed, closed, key, "{}", config, {}).error() == "cancelled");
    auto console = makeConfig(Platform::PlayStation);
    console.gameVersion = config.gameVersion;
    check(detail::authenticateWithWindow(redeemed, window, key, "{}", console, {}).error() == "unsupported");

    auto custom = config;
    custom.clientId = "custom";
    custom.deviceType = "Console";
    custom.deviceVersion = "2";
    unsigned exchanges = 0;
    const detail::Transport xbl = [&](const detail::Request& request, std::stop_token) -> detail::Response {
        ++exchanges;
        const auto body = detail::Json::parse(request.body);
        if (exchanges == 1) {
            check(body.at("Properties").at("ProofKey").at("crv") == "P-256");
            check(body.at("Properties").at("DeviceType") == "Console");
            check(body.at("Properties").at("Version") == "2");
            return {200, R"({"Token":"device"})"};
        }
        if (exchanges == 2) {
            check(body.at("DeviceToken") == "device");
            check(body.at("AppId") == custom.clientId);
            return {200,
                    R"({"UserToken":{"Token":"user"},"TitleToken":{"Token":"title"},"AuthorizationToken":{"Token":"live","DisplayClaims":{"xui":[{"uhs":"123"}]}}})"};
        }

        check(body.at("Properties").at("UserTokens").at(0) == "user");
        return {200, R"({"Token":"test","DisplayClaims":{"xui":[{"uhs":"123"}]}})"};
    };
    auto tokens = detail::xbox(xbl, "consented", custom, {});
    check(tokens && exchanges == 5);
    check(tokens->minecraft == "XBL3.0 x=123;test");
    check(tokens->xbox == "XBL3.0 x=123;live");

    Account account;
    const detail::Transport profile = [&](const detail::Request& request, std::stop_token) -> detail::Response {
        check(request.url.starts_with("https://profile.xboxlive.com/users/me/") && request.body.empty());
        check(request.headers.at(1).second == tokens->xbox);
        return {200,
                R"({"profileUsers":[{"settings":[{"id":"GameDisplayPicRaw","value":"https://example.invalid/a"},{"id":"Gamerscore","value":"42"}]}]})"};
    };
    detail::loadProfile(profile, tokens->xbox, account, {});
    check(account.avatarUrl == "https://example.invalid/a" && account.gamerscore == "42");

    Account anonymous;
    detail::loadProfile(malformed, tokens->xbox, anonymous, {});
    check(anonymous.avatarUrl.empty() && anonymous.gamerscore.empty());

    unsigned discovery = 0;
    const detail::Transport untrusted = [&](const detail::Request&, std::stop_token) -> detail::Response {
        ++discovery;
        return {200,
                R"({"result":{"serviceEnvironments":{"auth":{"prod":{"serviceUri":"https://example.invalid","issuer":"https://example.invalid"}}}}})"};
    };
    check(!detail::bedrock(untrusted, *tokens, "test", config.gameVersion, {}));
    check(discovery == 1);

    const Session session{"1", config.gameVersion, "xbox", {}, "MCToken a", "entity"};
    bool listed = true;
    const detail::Transport market = [&](const detail::Request& request, std::stop_token) -> detail::Response {
        if (request.url.starts_with("https://entitlements.mktpl.minecraft-services.net/")) {
            check(request.headers.back().second == "MCToken a");
            return {200,
                    R"({"result":{"inventory":{"entitlements":[{"id":"item","offerIds":["a"],"packId":"p"},{"id":"other","offerIds":["a"],"packId":"q"},{"id":"b"}],"virtualCurrencyBalances":[{"type":"Minecoin","currencyStack":"Paid","amount":1},{"type":"Minecoin","currencyStack":"Total","amount":320}]}}})"};
        }

        check(request.url == "https://20ca2.playfabapi.com/Catalog/GetItems" && request.body == R"({"Ids":["a","b"]})");
        check(request.headers.front().second == "entity");
        if (!listed)
            return {500, {}};

        return {200,
                R"({"data":{"Items":[{"Id":"b","ContentType":"skinpack","Title":{"zh-CN":" ","en-US":null,"ja-JP":42,"NEUTRAL":"Pack","fr-FR":"Lot"},"DisplayProperties":{"creatorName":"Studio"},"Images":[null,{"Type":"Screenshot","Url":"https://example.invalid/s"},{"Type":"Thumbnail","Url":"https://example.invalid/t"},{"Type":"Icon","Url":"http://example.invalid/unsafe"}]}]}})"};
    };
    auto inventory = detail::inventory(market, session, {});
    check(inventory && inventory->minecoins == 320 && inventory->purchases.size() == 2);
    check(inventory->purchases[0].packIds == std::vector<std::string>{"p", "q"}
          && inventory->purchases[0].name.empty());
    check(inventory->purchases[1].name == "Pack" && inventory->purchases[1].creator == "Studio");
    check(inventory->purchases[1].titles.size()==1 && inventory->purchases[1].titles.at("NEUTRAL")=="Pack");
    check(inventory->purchases[1].imageUrl == "https://example.invalid/t" && inventory->purchases[1].type == "skinpack");
    listed = false;
    inventory = detail::inventory(market, session, {});
    check(inventory && inventory->purchases.size() == 2 && inventory->purchases[1].name.empty());

    // 两套模组共享礼包。独立商品在前或在后都要查，重复关联只保留一份。
    const detail::Transport bundled = [&](const detail::Request& req, std::stop_token) -> detail::Response {
        if (req.url.starts_with("https://entitlements.mktpl.minecraft-services.net/"))
            return {200,R"({"result":{"inventory":{"entitlements":[{"offerIds":["bundle","farm","farm"],"packId":"bp"},{"offerIds":["farm","bundle"],"packId":"rp"},{"offerIds":["bundle","garden"],"packId":"second"}]}}})"};
        check(req.body == R"({"Ids":["bundle","farm","garden"]})");
        return {200,R"({"data":{"Items":[{"Id":"bundle","Title":{"NEUTRAL":"Starter Pack"}},{"Id":"farm","Title":{"NEUTRAL":"Farm"},"Tags":["addon"],"Images":[{"Type":"Thumbnail","Url":"https://example.invalid/t"},{"Type":"PackIcon","Url":"https://example.invalid/i"}]},{"Id":"garden","Title":{"NEUTRAL":"Garden"},"Tags":["resourcepack"]}]}})"};
    };
    const auto variants=detail::inventory(bundled,session,{});
    check(variants && variants->purchases.size()==3);
    check(variants->purchases[1].imageUrl=="https://example.invalid/i");
    check(variants->purchases[1].packIds==std::vector<std::string>{"bp","rp"});
    check(variants->purchases[2].packIds==std::vector<std::string>{"second"});

    // 同一商品和包即使调换了顺序，也不再查目录。删除商品不能复用旧所有权。
    unsigned catalogCalls=0;
    std::string entries=R"([{"offerIds":["garden","bundle"],"packId":"second"},{"offerIds":["bundle","farm"],"packId":"rp"},{"offerIds":["farm","bundle"],"packId":"bp"}])";
    std::string idsRequested;
    const detail::Transport delta=[&](const detail::Request& req, std::stop_token) -> detail::Response {
        if (req.url.contains("inventory"))
            return {200,R"({"result":{"inventory":{"entitlements":)" + entries + "}}}"};
        ++catalogCalls;
        idsRequested=req.body;
        return {200,R"({"data":{"Items":[{"Id":"farm","Title":{"en-US":"Farm 2","ja-JP":"農場"}},{"Id":"new","Title":{"NEUTRAL":"New"}}]}})"};
    };
    auto compared=detail::inventory(delta,session,{},&*variants);
    check(compared && compared->reusedIds.size()==3 && catalogCalls==0);
    check(compared->purchases[0].titles.at("NEUTRAL")=="Garden");
    entries=R"([{"offerIds":["garden"],"packId":"second"}])";
    compared=detail::inventory(delta,session,{},&*variants);
    check(compared && compared->purchases.size()==1 && compared->purchases[0].name=="Garden" && catalogCalls==0);
    entries=R"([{"offerIds":["garden"],"packId":"second"},{"offerIds":["farm"],"packId":"changed"},{"offerIds":["new"],"packId":"new-pack"}])";
    compared=detail::inventory(delta,session,{},&*variants);
    check(compared && compared->reusedIds==std::vector<std::string>{"garden"} && catalogCalls==1);
    check(idsRequested==R"({"Ids":["farm","new"]})" && compared->purchases[1].name=="Farm 2" && compared->purchases[2].name=="New");
    check(detail::inventory(delta,session,{}).has_value() && idsRequested==R"({"Ids":["garden","farm","new"]})");

    // 只有旧版单语言条目需补查，已拿到的翻译可直接复用。
    auto legacy=*compared;
    legacy.purchases[1].titles.clear();
    compared=detail::inventory(delta,session,{},&legacy);
    check(compared && idsRequested==R"({"Ids":["farm"]})" && compared->reusedIds.size()==2);
    check(compared->purchases[1].titles.at("ja-JP")=="農場" && compared->purchases[1].name=="Farm 2");
    const auto reused=detail::inventory(delta,session,{},&*compared);
    check(reused && reused->reusedIds.size()==3 && reused->purchases[1].titles.at("en-US")=="Farm 2");

    // 跨过 SDK 的 50 项目录批次边界，检查中文名、类型及缺少详情的商品。
    unsigned batches = 0;
    const detail::Transport many = [&](const detail::Request& req, std::stop_token) -> detail::Response {
        using J = detail::Json;
        if (req.url.contains("inventory")) {
            J items=J::array();
            for(int i=0;i<51;++i) items.push_back({{"id",std::to_string(i)},{"packId","pack-"+std::to_string(i)}});
            J response;
            response["result"]["inventory"]["entitlements"]=items;
            return {200,response.dump()};
        }
        ++batches;
        const auto ids=J::parse(req.body).at("Ids");
        check(ids.size()==(batches==1 ? 50 : 1));
        J metadata=J::array();
        for(const auto& id:ids) {
            if(id=="5") continue;
            metadata.push_back({{"Id",id},{"Title",{{"zh-CN","农场"},{"en-US","Farm"},{"ja-JP","農場"},{"NEUTRAL","Base"}}},{"Tags",{"addon"}},
                 {"DisplayProperties",J{{"packIdentity",J::array({
                    J{{"type","resourcepack"},{"version","1.0.22"},{"uuid","11111111-1111-1111-1111-111111111111"}},
                    J{{"type","resourcepack"},{"version","invalid"},{"uuid","22222222-2222-2222-2222-222222222222"}}
                 })}}},
                 {"Contents",J::array({J{{"Id","demo-attachment"},{"Type","addon"},{"Tags",{"optimized-1.26.60"}},{"Url","https://example.invalid/pack.mcaddon"},
                    {"MinClientVersion","1.20.0"},{"MaxClientVersion","1.27.0"}},
                    J{{"Url","http://example.invalid/skip"}},nullptr})}});
              metadata.push_back({{"Id","unowned"},{"Contents",J::array({J{{"Url","https://example.invalid/not-owned"}}})}});
        }
        J response;
        response["data"]["Items"]=metadata;
        return {200,response.dump()};
    };
    unsigned limitedCalls=0;
    const detail::Transport limited=[&](const detail::Request& req, std::stop_token stop) -> detail::Response {
        if (req.url.contains("inventory")) return many(req,stop);
        ++limitedCalls;
        return {429,{}};
    };
    const auto limitedResult=detail::inventory(limited,session,{});
    check(!limitedResult && limitedResult.error().ends_with("(HTTP 429)") && limitedCalls==1);
    auto batchResult=detail::inventory(many,session,{});
    check(batchResult && batchResult->purchases.size()==51 && batches==2);
    check(batchResult->purchases[50].name=="农场" && batchResult->purchases[0].type=="addon");
    check(batchResult->purchases[5].name.empty() && batchResult->purchases[5].id=="5");
    check(!batchResult->purchases[5].listed && batchResult->purchases[5].files.empty());
    const auto& last = batchResult->purchases[50];
    check(last.titles.size()==4 && last.titles.at("zh-CN")=="农场" && last.titles.at("en-US")=="Farm");
    check(last.titles.at("ja-JP")=="農場" && last.titles.at("NEUTRAL")=="Base");
    check(last.listed && last.files.size() == 1 && last.files[0].type == "addon");
    check(last.files[0].minVersion == "1.20.0" && last.files[0].maxVersion == "1.27.0");
    check(last.files[0].url == "https://example.invalid/pack.mcaddon");
    check(last.files[0].contentId=="demo-attachment");
    check(last.contentCount==3 && last.files[0].optimizedFor=="1.26.60");
    check(last.identities.size()==1 && last.identities[0].version=="1.0.22");
    check(last.identities[0].type=="resourcepack" && last.identities[0].uuid=="11111111-1111-1111-1111-111111111111");

    const detail::Transport unsignedToken = [](const detail::Request& request, std::stop_token) -> detail::Response {
        if (request.url.ends_with("/multiplayer/session/start"))
            return {200, R"({"result":{"signedToken":"e30.e30.sig"}})"};

        return {200, "{}"};
    };
    check(!detail::multiplayerToken(unsignedToken, session.minecraft, publicKey, {}));

    const detail::Transport unused = [](const detail::Request&, std::stop_token) -> detail::Response {
        throw std::runtime_error("unexpected request");
    };
    check(detail::authenticate(unused, prompt, nullptr, "{}", config, {}).error() == "key");
    check(detail::authenticate(unused, prompt, key, "[]", config, {}).error() == "arguments");
    check(multiplayerToken(session, {}).error() == "arguments");
    check(multiplayerToken({}, publicKey).error() == "unavailable");
    BCryptDestroyKey(key);
}
