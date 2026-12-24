#pragma once

#include <string>

// 只向 Flutter 返回界面所需的字段。续期凭证只由 Windows 原生层加密管理。
std::string MarketplaceCall(const std::string& command,
                            const std::string& client,
                            const std::string& game_version);
void StopMarketplace();

