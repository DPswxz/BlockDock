#include "internal.hpp"

#include <Windows.h>
#include <bcrypt.h>

#include <array>
#include <cstdint>
#include <limits>

namespace bedrock::account::detail {
    namespace {
        struct Proof {
            BCRYPT_KEY_HANDLE key = nullptr;

            Proof() = default;
            Proof(const Proof&) = delete;
            Proof& operator=(const Proof&) = delete;

            ~Proof() {
                if (this->key)
                    BCryptDestroyKey(this->key);
            }

            Result<Json> generate() {
                if (BCryptGenerateKeyPair(BCRYPT_ECDSA_P256_ALG_HANDLE, &this->key, 256, 0) < 0)
                    return std::unexpected(BEDROCK_STR("Xbox proof key generation failed"));
                if (BCryptFinalizeKeyPair(this->key, 0) < 0)
                    return std::unexpected(BEDROCK_STR("Xbox proof key finalization failed"));

                std::array<unsigned char, sizeof(BCRYPT_ECCKEY_BLOB) + 64> publicKey{};
                ULONG written = 0;
                if (BCryptExportKey(this->key, nullptr, BCRYPT_ECCPUBLIC_BLOB, publicKey.data(),
                                    static_cast<ULONG>(publicKey.size()), &written, 0)
                    < 0)
                    return std::unexpected(BEDROCK_STR("Xbox proof key export failed"));
                if (written != publicKey.size())
                    return std::unexpected(BEDROCK_STR("Invalid Xbox proof key size"));

                const auto* coordinates = reinterpret_cast<const char*>(publicKey.data() + sizeof(BCRYPT_ECCKEY_BLOB));
                auto x = encode(std::string_view(coordinates, 32), true);
                auto y = encode(std::string_view(coordinates + 32, 32), true);
                if (x.empty() || y.empty())
                    return std::unexpected(BEDROCK_STR("Xbox proof key encoding failed"));

                return Json{
                        {BEDROCK_STR("kty"), BEDROCK_STR("EC")},    {BEDROCK_STR("crv"), BEDROCK_STR("P-256")},
                        {BEDROCK_STR("alg"), BEDROCK_STR("ES256")}, {BEDROCK_STR("use"), BEDROCK_STR("sig")},
                        {BEDROCK_STR("x"), std::move(x)},           {BEDROCK_STR("y"), std::move(y)},
                };
            }

            Result<std::string> sign(std::string_view path, std::string_view body) const {
                FILETIME time{};
                GetSystemTimePreciseAsFileTime(&time);
                const auto timestamp = (static_cast<std::uint64_t>(time.dwHighDateTime) << 32) | time.dwLowDateTime;

                std::string prefix(3, '\0');
                prefix.push_back('\1');
                for (int shift = 56; shift >= 0; shift -= 8)
                    prefix.push_back(static_cast<char>((timestamp >> shift) & 0xff));

                // Version, timestamp, method, path, empty Authorization and body are NUL-delimited.
                std::string message(prefix, 0, 4);
                message.push_back('\0');
                message.append(prefix, 4, 8);
                message.push_back('\0');
                message.append(BEDROCK_STR("POST"));
                message.push_back('\0');
                message.append(path);
                message.append(2, '\0');
                message.append(body);
                message.push_back('\0');

                if (message.size() > std::numeric_limits<ULONG>::max())
                    return std::unexpected(BEDROCK_STR("Xbox request too large to sign"));

                std::array<unsigned char, 32> digest{};
                if (BCryptHash(BCRYPT_SHA256_ALG_HANDLE, nullptr, 0, reinterpret_cast<PUCHAR>(message.data()),
                               static_cast<ULONG>(message.size()), digest.data(), static_cast<ULONG>(digest.size()))
                    < 0)
                    return std::unexpected(BEDROCK_STR("Xbox request hashing failed"));

                std::array<unsigned char, 64> signature{};
                ULONG written = 0;
                if (BCryptSignHash(this->key, nullptr, digest.data(), static_cast<ULONG>(digest.size()),
                                   signature.data(), static_cast<ULONG>(signature.size()), &written, 0)
                    < 0)
                    return std::unexpected(BEDROCK_STR("Xbox request signing failed"));
                if (written != signature.size())
                    return std::unexpected(BEDROCK_STR("Invalid Xbox signature size"));

                prefix.append(reinterpret_cast<const char*>(signature.data()), signature.size());
                auto encoded = encode(prefix);
                if (encoded.empty())
                    return std::unexpected(BEDROCK_STR("Xbox signature encoding failed"));

                return encoded;
            }
        };

        Result<Json> post(const Transport& send, std::stop_token stop, const Proof& proof, std::string_view host,
                          std::string_view path, const Json& payload, bool sisu = false) {
            if (stop.stop_requested())
                return std::unexpected(BEDROCK_STR("Xbox authentication cancelled"));

            Request request;
            request.url = BEDROCK_STR("https://");
            request.url.append(host);
            request.url.append(path);
            request.body = payload.dump();
            request.contentType = BEDROCK_STR("application/json");

            auto signedRequest = proof.sign(path, request.body);
            if (!signedRequest)
                return std::unexpected(std::move(signedRequest.error()));

            request.headers = {
                    {BEDROCK_STR("User-Agent"), BEDROCK_STR("XAL")},
                    {BEDROCK_STR("Signature"), std::move(*signedRequest)},
            };
            if (!sisu)
                request.headers.emplace_back(BEDROCK_STR("x-xbl-contract-version"), BEDROCK_STR("1"));

            if (stop.stop_requested())
                return std::unexpected(BEDROCK_STR("Xbox authentication cancelled"));

            const auto response = send(request, stop);
            if (stop.stop_requested())
                return std::unexpected(BEDROCK_STR("Xbox authentication cancelled"));
            if (response.status != 200)
                return std::unexpected(BEDROCK_STR("Xbox ") + std::string(path)
                                       + BEDROCK_STR(" rejected the request (HTTP ") + std::to_string(response.status)
                                       + BEDROCK_STR(")"));

            auto parsed = Json::parse(response.body, nullptr, false);
            if (!parsed.is_object())
                return std::unexpected(BEDROCK_STR("Invalid Xbox response"));

            return parsed;
        }

        bool headerValue(std::string_view value) {
            if (value.empty())
                return false;

            for (const unsigned char byte : value)
                if (byte <= 32 || byte >= 127 || byte == ';')
                    return false;

            return true;
        }

        Result<std::string> authorizationHeader(const Json& response) {
            const auto& token = response.at(BEDROCK_STR("Token")).get_ref<const std::string&>();
            const auto& userHash = response.at(BEDROCK_STR("DisplayClaims"))
                                           .at(BEDROCK_STR("xui"))
                                           .at(0)
                                           .at(BEDROCK_STR("uhs"))
                                           .get_ref<const std::string&>();
            if (!headerValue(token))
                return std::unexpected(BEDROCK_STR("Invalid XSTS token"));
            if (!headerValue(userHash))
                return std::unexpected(BEDROCK_STR("Invalid XSTS user hash"));

            return BEDROCK_STR("XBL3.0 x=") + userHash + BEDROCK_STR(";") + token;
        }

        Result<std::string> authorize(const Transport& send, std::stop_token stop, const Proof& proof,
                                      const Json& properties, std::string_view relyingParty) {
            const Json payload{
                    {BEDROCK_STR("RelyingParty"), relyingParty},
                    {BEDROCK_STR("TokenType"), BEDROCK_STR("JWT")},
                    {BEDROCK_STR("Properties"), properties},
            };
            auto result = post(send, stop, proof, BEDROCK_STR("xsts.auth.xboxlive.com"), BEDROCK_STR("/xsts/authorize"),
                               payload);
            if (!result)
                return std::unexpected(std::move(result.error()));

            return authorizationHeader(*result);
        }
    }

    namespace {
        // Xbox 只允许向界面传回错误编号，不能传播服务原文或重定向地址。
        std::string xboxErrorCode(const std::string& body) {
            const auto data = Json::parse(body, nullptr, false);
            if (!data.is_object()) return {};
            const auto it = data.find("XErr");
            if (it == data.end() || !(it->is_number_unsigned() || it->is_string())) return {};
            const auto value = it->is_string() ? it->get<std::string>() : it->dump();
            if (value.empty() || value.size() > 10 || value.find_first_not_of("0123456789") != std::string::npos ||
                (value.size() == 10 && value > "4294967295")) return {};
            return " XErr " + value;
        }

        Result<Json> inventoryXboxPost(const Transport& send, const std::string& url, const Json& body,
                                       const std::string& stage, std::stop_token stop) {
            if (stop.stop_requested()) return std::unexpected("cancelled");
            const auto response = send({url, body.dump(), {{"x-xbl-contract-version", "1"}}, "application/json"}, stop);
            if (stop.stop_requested()) return std::unexpected("cancelled");
            if (response.status != 200)
                return std::unexpected(stage + xboxErrorCode(response.body) + " (HTTP " +
                                       std::to_string(response.status) + ")");
            auto result = Json::parse(response.body, nullptr, false);
            if (!result.is_object()) return std::unexpected(stage + " protocol");
            return result;
        }

        // 只接受游戏昵称。不得把账户姓名、邮箱、XUID 或授权信息作为昵称。
        std::string readGamertag(const Json& value) {
            if (!value.is_string()) return {};
            const auto& text = value.get_ref<const std::string&>();
            if (text.empty() || text.size() > 128 || text.find('@') != std::string::npos ||
                text.find_first_not_of(' ') == std::string::npos) return {};
            for (const unsigned char ch : text) {
                if (ch < 0x20 || ch == 0x7f) return {};
            }
            return text;
        }

        std::string claimGamertag(const Json& result) {
            const Json::json_pointer path("/DisplayClaims/xui/0");
            if (!result.contains(path)) return {};
            const auto& claims = result.at(path);
            for (const auto* key : {"gtg", "gt"}) {
                if (const auto it = claims.find(key); it != claims.end()) {
                    auto name = readGamertag(*it);
                    if (!name.empty()) return name;
                }
            }
            return {};
        }

        // 商城的 XSTS 可能省略玩家代号。只在缺失时使用同一次登录的 Xbox 资料授权。
        // 商城令牌不会发给资料接口，昵称请求失败也不能中断登录或同步。
        std::string xboxGamertag(const Transport& send, const std::string& token, std::stop_token stop) {
            if (stop.stop_requested()) return {};
            try {
                const auto xbox = inventoryXboxPost(send, "https://xsts.auth.xboxlive.com/xsts/authorize",
                    {{"RelyingParty", "http://xboxlive.com"}, {"TokenType", "JWT"},
                     {"Properties", {{"SandboxId", "RETAIL"}, {"UserTokens", Json::array({token})}}}},
                    "Xbox profile", stop);
                if (!xbox || stop.stop_requested()) return {};
                auto name = claimGamertag(*xbox);
                if (!name.empty()) return name;
                const auto authorization = authorizationHeader(*xbox);
                if (!authorization) return {};
                const auto response = send({
                    "https://profile.xboxlive.com/users/me/profile/settings?settings=Gamertag", {},
                    {{"Accept","application/json"}, {"Authorization", *authorization},
                     {"x-xbl-contract-version","2"}}, "application/json"}, stop);
                if (stop.stop_requested() || response.status != 200) return {};
                const auto profile = Json::parse(response.body, nullptr, false);
                const Json::json_pointer settings("/profileUsers/0/settings");
                if (!profile.contains(settings) || !profile.at(settings).is_array()) return {};
                for (const auto& setting : profile.at(settings)) {
                    if (setting.contains("id") && setting.at("id") == "Gamertag" && setting.contains("value"))
                        return readGamertag(setting.at("value"));
                }
            } catch (const std::exception&) {
                // 昵称是可选信息。
            }
            return {};
        }
    }

    // Microsoft Entra 个人账号授权后，按 Xbox 公布的用户认证和 XSTS 流程请求商城所需的票据。
    // https://docs.xbox.com/services/xbox-services/fundamentals/s2s-auth-calls/service-authentication/live-website-authentication
    Result<std::string> inventoryAuthorization(const Transport& send, const std::string& accessToken,
                                               std::string& displayName, std::stop_token stop) {
        if (accessToken.empty()) return std::unexpected("microsoft");
        std::string stage = "Xbox user";
        try {
            const auto user = inventoryXboxPost(send, "https://user.auth.xboxlive.com/user/authenticate",
                {{"RelyingParty", "http://auth.xboxlive.com"}, {"TokenType", "JWT"},
                 {"Properties", {{"AuthMethod", "RPS"}, {"SiteName", "user.auth.xboxlive.com"},
                                 {"RpsTicket", "d=" + accessToken}}}}, stage, stop);
            if (!user) return std::unexpected(user.error());
            const auto& token = user->at("Token").get_ref<const std::string&>();
            if (!headerValue(token)) return std::unexpected(stage + " protocol");

            stage = "Xbox XSTS";
            const auto grant = inventoryXboxPost(send, "https://xsts.auth.xboxlive.com/xsts/authorize",
                {{"RelyingParty", "https://b980a380.minecraft.playfabapi.com/"}, {"TokenType", "JWT"},
                 {"Properties", {{"SandboxId", "RETAIL"}, {"UserTokens", Json::array({token})}}}}, stage, stop);
            if (!grant) return std::unexpected(grant.error());
            auto auth = authorizationHeader(*grant);
            if (!auth) return std::unexpected(stage + " protocol");
            displayName = claimGamertag(*grant);
            if (displayName.empty()) displayName = claimGamertag(*user);
            if (displayName.empty()) displayName = xboxGamertag(send, token, stop);
            return auth;
        } catch (const Json::exception&) {
            return std::unexpected(stage + " protocol");
        }
    }

    Result<XboxTokens> xbox(const Transport& send, const std::string& accessToken, const Config& config,
                            std::stop_token stop) {
        if (stop.stop_requested())
            return std::unexpected(BEDROCK_STR("Xbox authentication cancelled"));
        if (accessToken.empty())
            return std::unexpected(BEDROCK_STR("Missing Microsoft access token"));

        try {
            Proof proof;
            auto jwk = proof.generate();
            if (!jwk)
                return std::unexpected(std::move(jwk.error()));

            const auto deviceId = uuid();
            if (deviceId.empty())
                return std::unexpected(BEDROCK_STR("Xbox device ID generation failed"));

            const Json devicePayload{
                    {BEDROCK_STR("RelyingParty"), BEDROCK_STR("http://auth.xboxlive.com")},
                    {BEDROCK_STR("TokenType"), BEDROCK_STR("JWT")},
                    {BEDROCK_STR("Properties"),
                     {
                             {BEDROCK_STR("AuthMethod"), BEDROCK_STR("ProofOfPossession")},
                             {BEDROCK_STR("Id"), BEDROCK_STR("{") + deviceId + BEDROCK_STR("}")},
                             {BEDROCK_STR("SerialNumber"), BEDROCK_STR("{") + deviceId + BEDROCK_STR("}")},
                             {BEDROCK_STR("DeviceType"), config.deviceType},
                             {BEDROCK_STR("Version"), config.deviceVersion},
                             {BEDROCK_STR("ProofKey"), *jwk},
                     }},
            };
            auto device = post(send, stop, proof, BEDROCK_STR("device.auth.xboxlive.com"),
                               BEDROCK_STR("/device/authenticate"), devicePayload);
            if (!device)
                return std::unexpected(std::move(device.error()));

            const auto& deviceToken = device->at(BEDROCK_STR("Token")).get_ref<const std::string&>();
            if (deviceToken.empty())
                return std::unexpected(BEDROCK_STR("Missing Xbox device token"));

            const Json sisuPayload{
                    {BEDROCK_STR("AccessToken"), (config.consumerDeviceCode ? "d=" : BEDROCK_STR("t=")) + accessToken},
                    {BEDROCK_STR("AppId"), config.clientId},
                    {BEDROCK_STR("DeviceToken"), deviceToken},
                    {BEDROCK_STR("Sandbox"), BEDROCK_STR("RETAIL")},
                    {BEDROCK_STR("UseModernGamertag"), true},
                    {BEDROCK_STR("SiteName"), BEDROCK_STR("user.auth.xboxlive.com")},
                    {BEDROCK_STR("RelyingParty"), BEDROCK_STR("http://xboxlive.com")},
                    {BEDROCK_STR("ProofKey"), *jwk},
            };
            auto session = post(send, stop, proof, BEDROCK_STR("sisu.xboxlive.com"), BEDROCK_STR("/authorize"),
                                sisuPayload, true);
            if (!session)
                return std::unexpected(std::move(session.error()));

            const auto& titleToken =
                    session->at(BEDROCK_STR("TitleToken")).at(BEDROCK_STR("Token")).get_ref<const std::string&>();
            const auto& userToken =
                    session->at(BEDROCK_STR("UserToken")).at(BEDROCK_STR("Token")).get_ref<const std::string&>();
            if (titleToken.empty())
                return std::unexpected(BEDROCK_STR("Missing Xbox title token"));
            if (userToken.empty())
                return std::unexpected(BEDROCK_STR("Missing Xbox user token"));

            const Json properties{
                    {BEDROCK_STR("SandboxId"), BEDROCK_STR("RETAIL")},
                    {BEDROCK_STR("DeviceToken"), deviceToken},
                    {BEDROCK_STR("TitleToken"), titleToken},
                    {BEDROCK_STR("UserTokens"), Json::array({userToken})},
            };

            auto playfab =
                    authorize(send, stop, proof, properties, BEDROCK_STR("https://b980a380.minecraft.playfabapi.com/"));
            if (!playfab)
                return std::unexpected(std::move(playfab.error()));

            auto minecraft =
                    authorize(send, stop, proof, properties, BEDROCK_STR("https://multiplayer.minecraft.net/"));
            if (!minecraft)
                return std::unexpected(std::move(minecraft.error()));

            XboxTokens tokens{std::move(*playfab), std::move(*minecraft), {}, {}};
            const auto xboxLive = session->find(BEDROCK_STR("AuthorizationToken"));
            if (xboxLive != session->end())
                tokens.xbox = authorizationHeader(*xboxLive).value_or(std::string{});

            // Optional: an account refused by Realms can still join servers.
            tokens.realms =
                    authorize(send, stop, proof, properties, BEDROCK_STR("https://pocket.realms.minecraft.net/"))
                            .value_or(std::string{});
            return tokens;
        } catch (const Json::exception&) {
            if (stop.stop_requested())
                return std::unexpected(BEDROCK_STR("Xbox authentication cancelled"));

            return std::unexpected(BEDROCK_STR("Xbox authentication failed"));
        }
    }
}
