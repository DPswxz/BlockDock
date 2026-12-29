# BlockDock

**English** &emsp; [简体中文](README.zh-CN.md) &emsp; [Download for Windows x64](https://github.com/DPswxz/BlockDock/releases/latest)

Manage Minecraft Bedrock add-ons on Windows. Enable resource and behavior packs together, reorder them independently, and save presets for other worlds.

![BlockDock showing the mod library, pack sizes and resource pack load order](docs/screenshots/blockdock-en.png)

## Quick start

1. Close Minecraft. Extract the entire `-win-x64.zip` archive and run `BlockDock.exe`.
2. Select a world. Drop a `.mcaddon`, `.mcpack` or `.zip` file into the mod library, then enable the mod.
3. Set the load order under **Resources** and **Behavior**. Back up your world, then click **Apply to world**.

**Language** follows your Windows display language on first launch. BlockDock supports English, Simplified Chinese and Japanese. Other languages default to English. Use the language menu at the bottom left to change your preference.

Pack and Marketplace names follow the interface language. If a translation is missing, BlockDock uses English or the original name. Refresh the library once after upgrading to fetch names missing from an older offline cache. Your world and preset names stay as you wrote them.

## Worlds and My Library

- With Bedrock running, click **Continue** to return to the form with your settings intact, or go to the game’s main menu and choose **Import in Minecraft**. BlockDock saves a new `.mcworld` under `%LOCALAPPDATA%\BlockDock\world-imports` and requests import through `minecraft://?import=`. If nothing happens, click **Open folder** and select the file in **Worlds → Import world** in the game. Check that the game is using the intended account, then click **Done and refresh** after a successful import. Referenced templates and packs must be installed and available to that account.
- Click **Refresh world list** beside the plus sign in **Worlds** to rescan local worlds and mods. Pending edits are kept. If the game also changed the active world's pack list, BlockDock asks you to save your edits as a preset first.
- Click a **preset name** to see resource and behavior pack order, versions and selected configurations. **Load preset** changes the current draft. **New world** preselects the preset and its matching template if there is a unique match.
- In **New world → World template**, choose an installed random-seed template such as Better on Bedrock, then select an optional mod preset. Template packs are enabled automatically. Matching versions keep their load order and subpack settings. Minecraft checks access on first entry. Create fixed maps, locked templates and single-use worlds in Minecraft.
- **Standard worlds** support presets with shared, development and installed standalone Marketplace packs. BlockDock lists skipped packs and reasons before creation and keeps the original preset.
- **Cheats** controls Bedrock’s built-in world setting. Switching to Survival turns it off and switching to Creative turns it on. You can then change it manually. Enabling cheats disables achievements in that world. This setting adds no behavior pack.
- **Share across worlds** moves a world’s external mod into the shared folder. Use **Merge world copies** for identical copies. Back up shared mods separately when copying a world.
- **Account & Store → Sign in with Microsoft** opens the sign-in flow for **My Library**. Follow the instructions in your browser. The Windows release requires no Azure setup. Local mods work offline without sign-in.
- **Refresh** checks for new purchases and updates. Some Marketplace items still require an in-game download.

[Build from source](BUILD.md) &emsp; Independent community project. Not affiliated with Mojang or Microsoft.
