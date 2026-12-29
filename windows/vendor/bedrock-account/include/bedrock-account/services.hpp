#pragma once

#include <bedrock-account/login.hpp>

#include <cstdint>
#include <map>
#include <string>
#include <vector>

// Read-only services of a signed-in account. Every call is blocking.
namespace bedrock::account {
    struct Friend {
        std::string name;
        std::string xuid;
        std::string avatarUrl;
        std::string status;
        bool online = false;
    };

    struct Activity {
        std::string game;
        std::string details;
        std::string device;
    };

    struct Presence {
        bool online = false;
        std::vector<Activity> activities;
    };

    struct Game {
        std::string id;
        std::string name;
        std::string imageUrl;
        std::string lastPlayed;
        std::int64_t achievements = 0;
        std::int64_t gamerscore = 0;
        std::int64_t maxGamerscore = 0;
    };

    struct Achievement {
        std::string name;
        std::string description;
        std::string imageUrl;
        std::string unlockedAt;
        std::int64_t gamerscore = 0;
        bool unlocked = false;
    };

    struct Realm {
        std::int64_t id = 0;
        std::string name;
        std::string ownerXuid;
        std::int64_t daysLeft = 0;
        std::int64_t maxPlayers = 0;
        bool open = false;
        bool expired = false;
    };

    // 只保留已返回权益对应的目录附件。图片、预览和跳转地址不作为安装源。
    struct CatalogFile {
        std::string url;
        std::string type;
        std::string minVersion;
        std::string maxVersion;
        std::string optimizedFor{};
        std::string contentId{};
    };

    // DisplayProperties.packIdentity 中的每一条清单版本。与游戏兼容范围和商品标题分开。
    struct PackIdentity {
        std::string uuid;
        std::string type;
        std::string version;
    };

    // One Marketplace offer. A bundle holds several packs.
    struct Purchase {
        std::string id;
        std::vector<std::string> packIds;
        // Name, creator and image are empty when the Marketplace no longer lists the item.
        std::string name;
        std::string creator;
        std::string imageUrl;
        // Marketplace category, such as "PersonaDurable" or "MarketplaceDurableCatalog_V1.2".
        std::string type;
        bool listed = false;
        std::vector<CatalogFile> files;
        std::vector<PackIdentity> identities;
        std::size_t contentCount = 0;
        // Marketplace Title entries keyed by locale. Keep name for single-language clients.
        std::map<std::string, std::string> titles{};
    };

    struct Inventory {
        std::int64_t minecoins = 0;
        std::vector<Purchase> purchases;
        // 仅本次增量比对使用，不写入持久化清单。
        std::vector<std::string> reusedIds{};
    };

    // Multiplayer token for another connection key, without signing in again. publicKey is the base64 key found in the
    // x5u header of the tokens signed by that connection.
    [[nodiscard]] Result<std::string> multiplayerToken(const Session& session, const std::string& publicKey,
                                                       std::stop_token stop = {});
    [[nodiscard]] Result<std::vector<Friend>> friends(const Session& session, std::stop_token stop = {});
    [[nodiscard]] Result<Presence> presence(const Session& session, std::stop_token stop = {});
    [[nodiscard]] Result<std::vector<Game>> games(const Session& session, std::stop_token stop = {});
    // Xbox only lists the achievements of the edition matching the client ID. The list is empty for the other games,
    // even when their Game reports unlocked achievements.
    [[nodiscard]] Result<std::vector<Achievement>> achievements(const Session& session, const std::string& gameId,
                                                                std::stop_token stop = {});
    [[nodiscard]] Result<Inventory> inventory(const Session& session, std::stop_token stop = {},
                                              const Inventory* previous = nullptr);
    [[nodiscard]] Result<std::vector<Realm>> realms(const Session& session, std::stop_token stop = {});
}
