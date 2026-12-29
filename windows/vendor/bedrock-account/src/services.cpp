#include "internal.hpp"

#include <algorithm>
#include <charconv>
#include <iterator>
#include <span>

namespace bedrock::account::detail {
    namespace {
        std::string text(const Json& object, const std::string& key) {
            const auto value = object.find(key);
            if (value == object.end() || value->is_null())
                return {};

            if (value->is_string())
                return value->get<std::string>();

            return value->dump();
        }

        // The services send numbers either as JSON numbers or as strings.
        std::int64_t number(const Json& object, const std::string& key) {
            const auto value = text(object, key);
            std::int64_t result = 0;
            std::from_chars(value.data(), value.data() + value.size(), result);
            return result;
        }

        bool flag(const Json& object, const std::string& key) {
            const auto value = object.find(key);
            return value != object.end() && value->is_boolean() && value->get<bool>();
        }

        template <class Read>
        auto query(const Transport& send, const std::string& authorization, Request request, const std::string& stage,
                   std::stop_token stop, const Read& read) -> Result<decltype(read(Json{}))> {
            if (authorization.empty())
                return std::unexpected(BEDROCK_STR("unavailable"));

            request.headers.emplace_back(BEDROCK_STR("Accept"), BEDROCK_STR("application/json"));
            request.headers.emplace_back(BEDROCK_STR("Authorization"), authorization);
            try {
                const auto response = requestJson(send, std::move(request), stop, stage);
                if (!response)
                    return std::unexpected(response.error());

                return read(*response);
            } catch (const Json::exception&) {
                return std::unexpected(stage + BEDROCK_STR(" failed"));
            }
        }

        Request xboxRequest(std::string url, const std::string& contract) {
            return {std::move(url),
                    {},
                    {{BEDROCK_STR("x-xbl-contract-version"), contract},
                     {BEDROCK_STR("Accept-Language"), BEDROCK_STR("en-US")}},
                    {}};
        }
    }

    Result<std::vector<Friend>> friends(const Transport& send, const Session& session, std::stop_token stop) {
        const auto request = xboxRequest(
                BEDROCK_STR("https://peoplehub.xboxlive.com/users/me/people/friends/decoration/presenceDetail"),
                BEDROCK_STR("7"));
        return query(send, session.xbox, request, BEDROCK_STR("Xbox friends"), stop, [](const Json& response) {
            std::vector<Friend> result;
            for (const auto& person : response.at(BEDROCK_STR("people"))) {
                Friend entry;
                entry.name = text(person, BEDROCK_STR("gamertag"));
                entry.xuid = text(person, BEDROCK_STR("xuid"));
                entry.avatarUrl = text(person, BEDROCK_STR("displayPicRaw"));
                entry.status = text(person, BEDROCK_STR("presenceText"));
                entry.online = text(person, BEDROCK_STR("presenceState")) == BEDROCK_STR("Online");
                result.push_back(std::move(entry));
            }
            return result;
        });
    }

    Result<Presence> presence(const Transport& send, const Session& session, std::stop_token stop) {
        const auto request =
                xboxRequest(BEDROCK_STR("https://userpresence.xboxlive.com/users/me?level=all"), BEDROCK_STR("3"));
        return query(send, session.xbox, request, BEDROCK_STR("Xbox presence"), stop, [](const Json& response) {
            Presence result;
            result.online = text(response, BEDROCK_STR("state")) == BEDROCK_STR("Online");
            for (const auto& device : response.value(BEDROCK_STR("devices"), Json::array())) {
                for (const auto& title : device.value(BEDROCK_STR("titles"), Json::array())) {
                    Activity activity;
                    activity.game = text(title, BEDROCK_STR("name"));
                    activity.device = text(device, BEDROCK_STR("type"));
                    const auto details = title.find(BEDROCK_STR("activity"));
                    if (details != title.end())
                        activity.details = text(*details, BEDROCK_STR("richPresence"));

                    result.activities.push_back(std::move(activity));
                }
            }
            return result;
        });
    }

    Result<std::vector<Game>> games(const Transport& send, const Session& session, std::stop_token stop) {
        std::string url = BEDROCK_STR("https://titlehub.xboxlive.com/users/xuid(");
        url += session.xuid;
        url += BEDROCK_STR(")/titles/titlehistory/decoration/achievement,image?maxItems=1000");
        const auto request = xboxRequest(std::move(url), BEDROCK_STR("2"));
        return query(send, session.xbox, request, BEDROCK_STR("Xbox games"), stop, [](const Json& response) {
            std::vector<Game> result;
            for (const auto& title : response.at(BEDROCK_STR("titles"))) {
                Game game;
                game.id = text(title, BEDROCK_STR("titleId"));
                game.name = text(title, BEDROCK_STR("name"));
                game.imageUrl = text(title, BEDROCK_STR("displayImage"));
                const auto history = title.find(BEDROCK_STR("titleHistory"));
                if (history != title.end())
                    game.lastPlayed = text(*history, BEDROCK_STR("lastTimePlayed"));

                const auto progress = title.find(BEDROCK_STR("achievement"));
                if (progress != title.end()) {
                    game.achievements = number(*progress, BEDROCK_STR("currentAchievements"));
                    game.gamerscore = number(*progress, BEDROCK_STR("currentGamerscore"));
                    game.maxGamerscore = number(*progress, BEDROCK_STR("totalGamerscore"));
                }
                result.push_back(std::move(game));
            }
            return result;
        });
    }

    Result<std::vector<Achievement>> achievements(const Transport& send, const Session& session,
                                                  const std::string& gameId, std::stop_token stop) {
        const std::string digits = BEDROCK_STR("0123456789");
        if (gameId.empty() || gameId.find_first_not_of(digits) != std::string::npos)
            return std::unexpected(BEDROCK_STR("arguments"));

        std::string url = BEDROCK_STR("https://achievements.xboxlive.com/users/xuid(");
        url += session.xuid;
        url += BEDROCK_STR(")/achievements?maxItems=1000&titleId=");
        url += gameId;
        const auto request = xboxRequest(std::move(url), BEDROCK_STR("2"));
        return query(send, session.xbox, request, BEDROCK_STR("Xbox achievements"), stop, [](const Json& response) {
            std::vector<Achievement> result;
            for (const auto& entry : response.at(BEDROCK_STR("achievements"))) {
                Achievement achievement;
                achievement.name = text(entry, BEDROCK_STR("name"));
                achievement.description = text(entry, BEDROCK_STR("description"));
                achievement.unlocked = text(entry, BEDROCK_STR("progressState")) == BEDROCK_STR("Achieved");
                if (achievement.unlocked)
                    achievement.unlockedAt = text(entry.at(BEDROCK_STR("progression")), BEDROCK_STR("timeUnlocked"));

                for (const auto& reward : entry.value(BEDROCK_STR("rewards"), Json::array()))
                    if (text(reward, BEDROCK_STR("type")) == BEDROCK_STR("Gamerscore"))
                        achievement.gamerscore += number(reward, BEDROCK_STR("value"));

                const auto media = entry.value(BEDROCK_STR("mediaAssets"), Json::array());
                if (!media.empty())
                    achievement.imageUrl = text(media.front(), BEDROCK_STR("url"));

                result.push_back(std::move(achievement));
            }
            return result;
        });
    }

    namespace {
        void describe(Purchase& purchase, const Json& item) {
            purchase.listed = true;
            const auto contents = item.find("Contents");
            if (contents != item.end() && contents->is_array()) purchase.contentCount = contents->size();
            if (purchase.contentCount > 0 && purchase.contentCount <= 100) {
                for (const auto& file : *contents) {
                    if (!file.is_object()) continue;
                    const auto url = text(file, "Url");
                    if (url.size() > 8192 || !url.starts_with("https://")) continue;
                    std::string optimized;
                    if (const auto tags=file.find("Tags"); tags!=file.end() && tags->is_array()) {
                        for (const auto& tag:*tags) {
                            if(!tag.is_string()) continue;
                            const auto value = tag.get<std::string>();
                            if (value.starts_with("optimized-") && value.size()>10 && value.size()<40) {
                                optimized=value.substr(10);
                                break;
                            }
                        }
                    }
                    purchase.files.push_back({url, text(file, "Type"), text(file, "MinClientVersion"),
                                              text(file, "MaxClientVersion"), optimized, text(file, "Id")});
                }
            }
            const auto title = item.find(BEDROCK_STR("Title"));
            if (title != item.end() && title->is_object()) {
                // 保持旧版 name 的优先级，界面可直接用 titles 切换语言。
                for (const auto& locale : {BEDROCK_STR("zh-CN"), BEDROCK_STR("en-US"),
                                            BEDROCK_STR("NEUTRAL"), BEDROCK_STR("ja-JP")}) {
                    const auto value = title->find(locale);
                    if (value == title->end() || !value->is_string()) continue;
                    const auto& label = value->get_ref<const std::string&>();
                    if (label.find_first_not_of(" \t\r\n") == std::string::npos) continue;
                    purchase.titles.emplace(locale, label);
                    if (purchase.name.empty()) purchase.name = label;
                }
            }

            const auto properties = item.value(BEDROCK_STR("DisplayProperties"), Json::object());
            purchase.creator = text(properties, BEDROCK_STR("creatorName"));
            auto packs = properties.find("packIdentity");
            if (packs != properties.end() && packs->is_array() && packs->size() <= 256) {
                for (const auto& pack : *packs) {
                    if (!pack.is_object()) continue;
                    auto uuid = text(pack,"uuid");
                    auto version = text(pack,"version");
                    auto type = text(pack,"type");
                    if (uuid.size()!=36 || uuid.find_first_not_of("abcdefABCDEF0123456789-")!=std::string::npos ||
                        version.empty() || version.size()>40 || version.find_first_not_of("0123456789.")!=std::string::npos)
                        continue;
                    if (type.size()>32 || type.find_first_not_of("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-")!=std::string::npos)
                        type.clear();
                    purchase.identities.push_back({std::move(uuid), std::move(type), std::move(version)});
                }
            }
            purchase.type = text(item, BEDROCK_STR("ContentType"));
            for (const auto& tag : item.value("Tags", Json::array())) {
                if (purchase.type.starts_with("BundleOffer")) break;
                if (tag == "addon" || tag == "resourcepack" || tag == "worldtemplate" || tag == "mashup") {
                    purchase.type = tag.get<std::string>();
                    break;
                }
            }
            // 优先方形图标，再选商城缩略图。绝不把商品 Contents 中的附件当成封面。
            int best = 0;
            const auto images = item.find("Images");
            if (images == item.end() || !images->is_array()) return;
            for (const auto& image : *images) {
                if (!image.is_object()) continue;
                const auto url = text(image, "Url");
                if (url.size() > 8192 || !url.starts_with("https://")) continue;
                const auto type = text(image, "Type");
                const int priority = (type == "PackIcon" || type == "Icon") ? 4 :
                                     type == "Thumbnail" ? 3 :
                                     (type == "KeyArt" || type == "Poster") ? 2 : 1;
                if (priority > best) {
                    purchase.imageUrl = url;
                    best = priority;
                }
                if (best == 4) break;
            }
        }

        // The inventory only holds identifiers. A failure leaves the purchases without their description.
        Result<void> describe(const Transport& send, const Session& session, std::vector<Purchase>& purchases,
                      std::stop_token stop) {
            // Maximum accepted by the catalog.
            const std::size_t limit = 50;
            for (std::size_t start = 0; start < purchases.size(); start += limit) {
                const auto count = std::min(limit, purchases.size() - start);
                const std::span page(purchases.data() + start, count);
                Json ids = Json::array();
                for (const auto& purchase : page)
                    ids.push_back(purchase.id);

                Json body;
                body[BEDROCK_STR("Ids")] = std::move(ids);
                Request request;
                request.url = BEDROCK_STR("https://20ca2.playfabapi.com/Catalog/GetItems");
                request.body = body.dump();
                request.headers = {{BEDROCK_STR("X-EntityToken"), session.playfab}};
                try {
                    const auto response = requestJson(send, std::move(request), stop, BEDROCK_STR("Minecraft catalog"));
                    if (stop.stop_requested()) return {};
                    if (!response) {
                        // 遇到服务限流立即停止其余分页，不覆盖上次有效清单。
                        if (response.error().ends_with("(HTTP 429)"))
                            return std::unexpected(response.error());
                        continue;
                    }

                    for (const auto& item : response->at(BEDROCK_STR("data")).at(BEDROCK_STR("Items"))) {
                        const auto purchase = std::ranges::find(page, text(item, BEDROCK_STR("Id")), &Purchase::id);
                        if (purchase != page.end() && !purchase->listed) {
                            try {
                                describe(*purchase, item);
                            } catch (const Json::exception&) {
                                // 单个商品没有完整资料，仍继续处理其余商品。
                            }
                        }
                    }
                } catch (const Json::exception&) {
                    continue;
                }
            }
            return {};
        }
    }

    Result<Inventory> inventory(const Transport& send, const Session& session, std::stop_token stop,
                                const Inventory* previous) {
        Request request;
        request.url = BEDROCK_STR(
                "https://entitlements.mktpl.minecraft-services.net/api/v1.0/player/inventory?includeReceipt=false");
        auto result = query(
                send, session.minecraft, std::move(request), BEDROCK_STR("Minecraft inventory"), stop,
                [](const Json& response) {
                    const auto& content = response.at(BEDROCK_STR("result")).at(BEDROCK_STR("inventory"));
                    Inventory inventory;
                    for (const auto& balance : content.value(BEDROCK_STR("virtualCurrencyBalances"), Json::array()))
                        if (text(balance, BEDROCK_STR("type")) == BEDROCK_STR("Minecoin")
                            && text(balance, BEDROCK_STR("currencyStack")) == BEDROCK_STR("Total"))
                            inventory.minecoins = number(balance, BEDROCK_STR("amount"));

                    for (const auto& entry : content.at(BEDROCK_STR("entitlements"))) {
                        // 同一个包可能同时关联礼包与独立商品。保留全部候选，再按包标识归并。
                        auto offers = entry.value(BEDROCK_STR("offerIds"), std::vector<std::string>{});
                        const auto fallback = text(entry, BEDROCK_STR("id"));
                        const auto pack = text(entry, BEDROCK_STR("packId"));
                        std::erase(offers, std::string{});
                        if (offers.empty())
                            offers.push_back(fallback);
                        for (const auto& id : offers) {
                            auto purchase = std::ranges::find(inventory.purchases, id, &Purchase::id);
                            if (purchase == inventory.purchases.end()) {
                                inventory.purchases.push_back({.id = id});
                                purchase = std::prev(inventory.purchases.end());
                            }
                            if (std::ranges::find(purchase->packIds,pack)==purchase->packIds.end())
                                purchase->packIds.push_back(pack);
                        }
                    }
                    return inventory;
                });
        if (!result || session.playfab.empty() || stop.stop_requested()) return result;

        // 以这次返回的所有权为准。相同商品下的包 ID 已去重，顺序变化不需要查目录。
        // 首次同步及手动刷新没有 previous，仍查询每个商品以获取最新版和下载地址。
        std::vector<Purchase> pending;
        std::vector<std::size_t> slots;
        for (std::size_t i = 0; i < result->purchases.size(); ++i) {
            auto& purchase = result->purchases[i];
            if (previous) {
                const auto old = std::ranges::find(previous->purchases, purchase.id, &Purchase::id);
                // 只有单一 name 的旧版快照需要补查标题。未上架的商品无需反复查询。
                if (old != previous->purchases.end() && (old->name.empty() || !old->titles.empty()) &&
                    std::ranges::is_permutation(old->packIds, purchase.packIds)) {
                    purchase = *old;
                    result->reusedIds.push_back(purchase.id);
                    continue;
                }
            }
            slots.push_back(i);
            pending.push_back(std::move(purchase));
        }
        if (!pending.empty()) {
            const auto metadata = describe(send, session, pending, stop);
            if (!metadata) return std::unexpected(metadata.error());
            for (std::size_t i = 0; i < slots.size(); ++i)
                result->purchases[slots[i]] = std::move(pending[i]);
        }

        return result;
    }

    Result<std::vector<Realm>> realms(const Transport& send, const Session& session, std::stop_token stop) {
        Request request;
        request.url = BEDROCK_STR("https://bedrock.frontendlegacy.realms.minecraft-services.net/worlds");
        request.headers = {
                {BEDROCK_STR("User-Agent"), BEDROCK_STR("MCPE/UWP")},
                {BEDROCK_STR("Client-Version"), session.gameVersion},
        };
        return query(send, session.realms, std::move(request), BEDROCK_STR("Realms"), stop, [](const Json& response) {
            std::vector<Realm> result;
            for (const auto& server : response.at(BEDROCK_STR("servers"))) {
                Realm realm;
                realm.id = number(server, BEDROCK_STR("id"));
                realm.name = text(server, BEDROCK_STR("name"));
                realm.ownerXuid = text(server, BEDROCK_STR("ownerUUID"));
                realm.daysLeft = number(server, BEDROCK_STR("daysLeft"));
                realm.maxPlayers = number(server, BEDROCK_STR("maxPlayers"));
                realm.open = text(server, BEDROCK_STR("state")) == BEDROCK_STR("OPEN");
                realm.expired = flag(server, BEDROCK_STR("expired"));
                result.push_back(std::move(realm));
            }
            return result;
        });
    }
}

namespace bedrock::account {
    Result<std::string> multiplayerToken(const Session& session, const std::string& publicKey, std::stop_token stop) {
        if (publicKey.empty())
            return std::unexpected(BEDROCK_STR("arguments"));

        if (session.minecraft.empty())
            return std::unexpected(BEDROCK_STR("unavailable"));

        return detail::multiplayerToken(detail::sendHttps, session.minecraft, publicKey, stop);
    }

    Result<std::vector<Friend>> friends(const Session& session, std::stop_token stop) {
        return detail::friends(detail::sendHttps, session, stop);
    }

    Result<Presence> presence(const Session& session, std::stop_token stop) {
        return detail::presence(detail::sendHttps, session, stop);
    }

    Result<std::vector<Game>> games(const Session& session, std::stop_token stop) {
        return detail::games(detail::sendHttps, session, stop);
    }

    Result<std::vector<Achievement>> achievements(const Session& session, const std::string& gameId,
                                                  std::stop_token stop) {
        return detail::achievements(detail::sendHttps, session, gameId, stop);
    }

    Result<Inventory> inventory(const Session& session, std::stop_token stop, const Inventory* previous) {
        return detail::inventory(detail::sendHttps, session, stop, previous);
    }

    Result<std::vector<Realm>> realms(const Session& session, std::stop_token stop) {
        return detail::realms(detail::sendHttps, session, stop);
    }
}
