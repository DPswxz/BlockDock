// 中文模板也是查找键。只替换模板的编号参数，用户的名称、路径和数据保持原样。
const languageNames = {'zh': '简体中文', 'ja': '日本語', 'en': 'English'};
String appLanguage = 'zh';

// 基岩版语言文件使用 en_US 等名称，商城使用 en-US 等语言标记。
const _nameLocales = {
  'zh': ['zh_CN', 'zh-CN', 'zh-Hans', 'zh_Hans', 'zh'],
  'en': ['en_US', 'en-US', 'en', 'en_GB', 'en-GB'],
  'ja': ['ja_JP', 'ja-JP', 'ja'],
};

String? nameTranslation(Map<String, String> titles, String language) {
  if (titles.isEmpty) return null;
  final keys = _nameLocales[language] ?? [language];
  for (final key in keys) {
    final text = titles[key]?.trim();
    if (text != null && text.isNotEmpty) return text;
  }
  for (final entry in titles.entries) {
    if (keys.any((key) => key.toLowerCase() == entry.key.toLowerCase()) &&
        entry.value.trim().isNotEmpty) {
      return entry.value.trim();
    }
  }
  return null;
}

// 部分包把英文名复制到每份语言文件。遇到缺失或重复的译名时使用商城的对应译名。
Map<String, String> withStoreTitles(
  Map<String, String> local,
  Map<String, String>? store,
) {
  if (store == null || store.isEmpty) return local;
  final result = {...local};
  final english = nameTranslation(local, 'en');
  for (final code in languageNames.keys) {
    final current = nameTranslation(local, code);
    if (current != null && (code == 'en' || current != english)) continue;
    final translated = nameTranslation(store, code);
    if (translated != null) result[_nameLocales[code]!.first] = translated;
  }
  return result;
}

String localizedName(
  Map<String, String> titles,
  String original, {
  String? language,
}) {
  if (titles.isEmpty) return original;
  final code = language ?? appLanguage;
  return nameTranslation(titles, code) ??
      (code == 'en' ? null : nameTranslation(titles, 'en')) ??
      nameTranslation(titles, 'NEUTRAL') ??
      (original.trim().isEmpty ? null : original) ??
      titles.values.where((text) => text.trim().isNotEmpty).firstOrNull ??
      original;
}

final _slot = RegExp(r'\{(\d+)\}');
String tr(String key, [List<Object?> args = const []]) {
  final pair = translations[key];
  final template = switch (appLanguage) {
    'en' => pair?.$1 ?? key,
    'ja' => pair?.$2 ?? key,
    _ => key,
  };
  if (args.isEmpty) return template;
  return template.replaceAllMapped(
    _slot,
    (m) => args[int.parse(m[1]!)].toString(),
  );
}

// 保留原生服务返回的 HTTP 状态码。
String nativeText(String message) {
  if (translations.containsKey(message)) return tr(message);
  final i = message.lastIndexOf('（HTTP ');
  if (i < 0 || appLanguage == 'zh') return message;
  return '${tr(message.substring(0, i))} ${message.substring(i)}';
}

const translations = <String, (String, String)>{
  "合并世界副本": ("Merge world copies", "ワールド内のコピーを統合"),
  "转为共享模组": ("Share across worlds", "共有アドオンに変換"),
  "世界模板包含同 ID 的包，无法共享。": (
    "A world template contains a pack with the same ID. Sharing is unavailable.",
    "ワールドテンプレートに同じ ID のパックがあるため共有できません。",
  ),
  "检测到市场、开发或受保护的同 ID 包，无法共享。": (
    "A Marketplace, development or protected pack has the same ID. Sharing is unavailable.",
    "マーケットプレイス、開発用、または保護されたパックと ID が同じため共有できません。",
  ),
  "「{0}」存在版本、类型冲突或多个共享副本，已停止转换。": (
    "“{0}” has conflicting versions, pack types or multiple shared copies. Sharing stopped.",
    "「{0}」のバージョンや種類が異なるか、共有コピーが複数あるため変換を中止しました。",
  ),
  "「{0}」的同版本副本内容不同，已停止转换，所有文件均保留。": (
    "Copies of “{0}” have the same version but different contents. All files were kept.",
    "「{0}」の同じバージョンのコピーで内容が異なるため、すべてのファイルを残しました。",
  ),
  "转换中断，以下文件夹未能移回，请保留并检查。\n{0}": (
    "Sharing stopped. Keep and check these folders that could not be moved back.\n{0}",
    "変換を中止しました。元に戻せなかった以下のフォルダーを削除せずに確認してください。\n{0}",
  ),
  "正在核对世界副本": ("Checking world copies", "ワールド内のコピーを確認中"),
  "未启用": ("Disabled", "無効"),
  "部分启用": ("Partially enabled", "一部有効"),
  "以下 {0} 个世界的副本将合并到共享目录。": (
    "Copies in these worlds ({0}) will move to the shared folder.",
    "以下の {0} 個のワールド内のコピーを共有フォルダーに統合します。",
  ),
  "只移除内容完全相同的副本，预计节省 {0}。": (
    "Only identical copies will be removed, saving about {0}.",
    "内容が完全に一致するコピーだけを削除し、約 {0} を節約します。",
  ),
  "所有世界均可选择启用。各世界原有的启用状态、子包和载入顺序保持不变。": (
    "The mod will be available in all worlds. Each world keeps its activation settings, subpacks and load order.",
    "すべてのワールドで利用可能になります。有効状態、サブパック、読み込み順はワールドごとに維持されます。",
  ),
  "以后单独复制存档时，请一并备份共享模组。": (
    "When copying a world later, back up its shared mods too.",
    "今後ワールドをコピーする際は共有アドオンもバックアップしてください。",
  ),
  "确认共享": ("Confirm sharing", "共有する"),
  "正在合并到共享目录": ("Moving to the shared folder", "共有フォルダーに統合中"),
  "已转为共享模组": ("Mod shared", "共有に変換しました"),
  "重复文件未完全清理，请检查暂存目录。\n{0}": (
    "Some duplicate files remain. Check the temporary folder.\n{0}",
    "重複ファイルが残っています。一時フォルダーを確認してください。\n{0}",
  ),
  "「{0}」已共享，可在其他世界启用。": (
    "“{0}” is shared and can be enabled in other worlds.",
    "「{0}」を共有しました。他のワールドでも有効にできます。",
  ),
  "刷新模组列表": ("Refreshing mods", "アドオン一覧を更新中"),
  "默认浏览器未打开": ("Couldn’t open the browser", "ブラウザーを開けませんでした"),
  "请检查 Windows 默认浏览器设置。": (
    "Check your default browser in Windows.",
    "Windows の既定のブラウザーを確認してください。",
  ),
  "请在 Windows 设置中指定默认浏览器，再重试。": (
    "Set a default browser in Windows and retry.",
    "Windows で既定のブラウザーを設定し、もう一度お試しください。",
  ),
  "正在恢复整套商店文件": ("Restoring all packs", "パック一式を復元中"),
  "请先选择游戏目录。": ("Select a game folder first.", "先にゲームフォルダーを選んでください。"),
  "已恢复「{0}」的本机文件，游戏会核验使用权": (
    "Restored “{0}”. Minecraft will verify access.",
    "「{0}」を復元しました。利用権はゲームで確認されます。",
  ),
  "无法读取缓存": ("Can’t read cache", "キャッシュを読み取れません"),
  "请检查本机下载缓存目录的访问权限。": (
    "Check access to your download cache folder.",
    "ダウンロードキャッシュへのアクセス権を確認してください。",
  ),
  "下载缓存": ("Download cache", "ダウンロードキャッシュ"),
  "{0}  {1} 个文件": ("{0}  Files {1}", "{0}  {1} ファイル"),
  "完整附件可在重试和重装时复用。缓存上限 4 GB，优先清理最久未使用的文件。": (
    "Reuse complete files for retries and reinstalls. At 4 GB, the least recently used files are cleared first.",
    "再試行や再インストール時にダウンロード済みのファイルを再利用します。上限の 4 GB に達すると、長く使っていないものから削除します。",
  ),
  "清理会移除本机方块仓中各账号的下载缓存，不影响已安装的模组、世界或登录信息。": (
    "Clears cached downloads for all BlockDock accounts on this PC. Installed mods, worlds and sign-ins are kept.",
    "この PC の全アカウントのダウンロードキャッシュを削除します。導入済みのアドオン、ワールド、ログイン情報は残ります。",
  ),
  "清空缓存": ("Clear cache", "キャッシュを消去"),
  "清空下载缓存？": ("Clear download cache?", "ダウンロードキャッシュを消去しますか？"),
  "将释放约 {0}。重试安装时需要重新下载。": (
    "Free about {0}. Retrying an install will require downloading again.",
    "約 {0} 解放されます。再試行時は再ダウンロードが必要です。",
  ),
  "确认清空": ("Clear now", "消去する"),
  "正在清理下载缓存": ("Clearing cache", "キャッシュを消去中"),
  "仍有 {0} 个缓存文件被占用，请稍后重试。": (
    "Files still in use ({0}). Try again later.",
    "使用中のファイルが {0} 件あります。後でもう一度お試しください。",
  ),
  "已清空下载缓存": ("Cache cleared", "キャッシュを消去しました"),
  "账户与商店": ("Account & Store", "アカウントとストア"),
  "缓存": ("Cached", "キャッシュ"),
  "最近同步": ("Last sync", "最終同期"),
  "尚未同步": ("Not synced", "未同期"),
  "  自动登录已开启": ("  Auto sign-in on", "  自動ログイン有効"),
  "正在连接微软账户，请在「我的库」查看进度。": (
    "Connecting to Microsoft. Check My Library for progress.",
    "Microsoft に接続中です。「マイライブラリ」で進行状況を確認できます。",
  ),
  "登录后查看我的库，按包 ID 匹配本机文件。": (
    "Sign in to match your library to local packs by ID.",
    "ログインすると、パック ID でライブラリとローカルファイルを照合します。",
  ),
  "我的库": ("My Library", "マイライブラリ"),
  "我的库 {0}": ("My Library {0}", "マイライブラリ {0}"),
  "查看登录进度": ("Sign-in progress", "ログイン状況"),
  "登录微软账号": ("Sign in with Microsoft", "Microsoft でログイン"),
  "浏览商城": ("Marketplace", "マーケット"),
  "使用默认浏览器打开 dpswxz.com/bedrock": (
    "Open dpswxz.com/bedrock in your default browser",
    "既定のブラウザーで dpswxz.com/bedrock を開く",
  ),
  "账户与下载说明": ("Account and download help", "アカウントとダウンロードのヘルプ"),
  "登录和商城链接会在 Windows 默认浏览器中打开。请核对浏览器里选择的微软账号。断开方块仓不会退出浏览器或游戏中的账号。\n\n": (
    "Sign-in and store links open in your default browser. Check which Microsoft account is selected. Signing out of BlockDock keeps your game and browser sessions active.\n\n",
    "ログイン画面とマーケットプレイスは既定のブラウザーで開きます。Microsoft アカウントを確認してください。BlockDockからログアウトしても、ゲームとブラウザーではログイン状態が続きます。\n\n",
  ),
  "「登录微软账号」会请求独立的 Xbox 授权。请核对微软页面中的应用名称。库默认显示模组、世界和混搭包。装扮、礼包、其他内容和待核对的商品可在「其它」中查看。启用自动登录后，方块仓会按游戏目录加密保存续期凭证和清单。点「退出登录」可清除当前目录的记录。\n\n":
      (
        "Microsoft sign-in requests Xbox access. Check the app name on Microsoft’s page. Library shows mods, worlds and mash-ups by default. Find cosmetics, bundles and unverified items under Other. Auto sign-in encrypts your session and library per game folder. Sign out to erase these records.\n\n",
        "Microsoft でログインする際は Xbox の許可が必要です。Microsoft の画面でアプリ名を確認してください。ライブラリにはアドオン、ワールド、マッシュアップが表示されます。衣装やバンドル、未確認の項目は「その他」にあります。自動ログインではゲームフォルダーごとに認証情報と一覧を暗号化して保存します。ログアウトすると削除されます。\n\n",
      ),
  "点「下载并安装」或「更新」可查看预计大小和版本。确认后才下载，校验通过后自动安装。没有直装文件时可打开「下载方式」，选择浏览商品页或在基岩版内下载。已移入方块仓回收站的商店文件可直接恢复。":
      (
        "Install and Update show the size and versions first. Once confirmed, files download, verify and install automatically. Download options opens the official listing or the game. Restore deleted store files directly from Trash.",
        "インストールや更新の前に容量とバージョンを確認できます。確定後にダウンロード、検証、インストールを自動で行います。直接入手できない場合は「入手方法」から公式ページかゲームを開けます。ごみ箱からも復元できます。",
      ),
  "统计中": ("Calculating", "計算中"),
  "商城内容": ("Collection", "コンテンツ"),
  "{0} 项": ("{0} items", "{0} 件"),
  "缓存  {0} 项": ("Cached  {0} items", "キャッシュ  {0} 件"),
  "连接中": ("Connecting", "接続中"),
  "尚未关联本机游戏目录": ("No game folder linked", "ゲームフォルダー未連携"),
  "未选择游戏目录": ("No folder selected", "未選択"),
  "{0}  {1} 个世界": ("{0}  Worlds {1}", "{0}  {1} ワールド"),
  "读取提示": ("Scan warnings", "読み取りの警告"),
  "刷新": ("Refresh", "再読み込み"),
  "切换目录": ("Switch folder", "切り替え"),
  "刷新本机文件、同步库并检查更新": (
    "Refresh local files, sync library and check for updates",
    "ローカルファイルとライブラリを更新し、アップデートを確認",
  ),
  "更多生物群系  Biomes O’ Plenty": ("Biomes O’ Plenty", "Biomes O’ Plenty"),
  "已安装 {0}": ("Installed {0}", "導入済み {0}"),
  "搜索名称、作者或 ID": ("Search by name, creator or ID", "名前、作者、ID で検索"),
  "搜索名称或 UUID": ("Search names or UUIDs", "名前や UUID で検索"),
  "清空搜索": ("Clear search", "検索をクリア"),
  "全部": ("All", "すべて"),
  "市场包括免费和订阅内容。外部包括共享包、开发包及世界内的普通模组。": (
    "Marketplace includes free and subscription content. External includes shared, development and world packs.",
    "マーケットには無料・サブスクのコンテンツ、外部には共有・開発・ワールド内のパックが含まれます。",
  ),
  "没有匹配结果": ("No matches", "一致する項目なし"),
  "请更换关键词或清空搜索。": (
    "Try another search or clear the field.",
    "別のキーワードで検索するか、検索欄をクリアしてください。",
  ),
  "试试选择「全部」，或检查隐藏列表和当前游戏目录。": (
    "Select All or check hidden mods and the game folder.",
    "「すべて」を選ぶか、非表示リストとゲームフォルダーを確認してください。",
  ),
  "返回模组库": ("Back to mods", "アドオンへ"),
  "未选择世界": ("No world selected", "ワールド未選択"),
  "当前世界  {0}": ("World  {0}", "ワールド  {0}"),
  "待应用": ("Pending", "未適用"),
  "应用到世界": ("Apply to world", "ワールドに適用"),
  "打开游戏": ("Open game", "ゲームを起動"),
  "打开 Minecraft 基岩版，保留未应用的调整。": (
    "Open Minecraft Bedrock and keep pending changes in BlockDock.",
    "未適用の変更を残したまま Minecraft 統合版を起動します。",
  ),
  "一键恢复": ("Restore", "復元"),
  "有尚未应用的调整": ("Unapplied changes", "未適用の変更"),
  "继续将放弃本次启用、停用和排序调整。已保存的预设不受影响。": (
    "Continuing discards changes to enabled mods and load order. Saved presets are kept.",
    "続行すると有効状態や順序の変更が破棄されます。保存済みのプリセットは残ります。",
  ),
  "放弃调整": ("Discard", "破棄"),
  "目录不存在。\n{0}": ("Folder not found.\n{0}", "フォルダーがありません。\n{0}"),
  "无法打开文件夹": ("Can’t open folder", "フォルダーを開けません"),
  "设置未能写入": ("Can’t save settings", "設定を保存できません"),
  "正在读取世界": ("Reading world", "ワールドを読み込み中"),
  "无法读取配置": ("Can’t read settings", "設定を読み取れません"),
  "正在切换游戏目录": ("Switching game folder", "ゲームフォルダーを切り替え中"),
  "同时停用依赖模组": ("Disable dependent mods", "依存するアドオンも無効化"),
  "下列模组依赖「{0}」，需要一起停用。\n\n{1}": (
    "These mods depend on “{0}” and will also be disabled.\n\n{1}",
    "次のアドオンは「{0}」に依存するため、一緒に無効になります。\n\n{1}",
  ),
  "一起停用": ("Disable all", "まとめて無効化"),
  "无法调整模组": ("Can’t change mod", "アドオンを変更できません"),
  "切换模组版本": ("Switch versions", "バージョンを切り替え"),
  "以下版本将被替换，配套包会一起切换。\n\n{0}": (
    "The following versions and their paired packs will be replaced.\n\n{0}",
    "次のバージョンと対応するパックを一緒に切り替えます。\n\n{0}",
  ),
  "切换版本": ("Switch", "切り替え"),
  "已恢复整套显示": ("Mod visible again", "再表示しました"),
  "已隐藏「{0}」，启用状态不变。": (
    "“{0}” hidden. Its enabled state is unchanged.",
    "「{0}」を非表示にしました。有効状態は変わりません。",
  ),
  "「{0}」已归入{1}": ("“{0}” moved to {1}", "「{0}」を「{1}」に分類しました"),
  "设置分类": ("Set category", "カテゴリー設定"),
  "输入自定义分类": ("Enter a custom category", "カテゴリーを入力"),
  "恢复自动分类": ("Auto categorize", "自動分類に戻す"),
  "使用新分类": ("Use category", "分類を適用"),
  "保存模组预设": ("Save preset", "プリセットを保存"),
  "保存当前 {0} 个模组的版本、子包选项与载入顺序。": (
    "Save versions, subpacks and load order for {0} mods.",
    "{0} 件のバージョン、サブパック、読み込み順を保存します。",
  ),
  "例如   生存  农场与家具": ("e.g. Survival  Farming", "例 サバイバル  農場"),
  "已有同名预设，保存后将覆盖。": (
    "A preset with this name already exists and will be replaced.",
    "同じ名前のプリセットを上書きします。",
  ),
  "覆盖预设": ("Replace preset", "上書き保存"),
  "保存预设": ("Save preset", "保存"),
  "已删除预设": ("Preset deleted", "削除しました"),
  "已保存预设「{0}」": ("Preset “{0}” saved", "「{0}」を保存しました"),
  "预设更新失败": ("Preset update failed", "プリセット更新失敗"),
  "删除预设": ("Delete preset", "プリセット削除"),
  "确定删除「{0}」吗？世界和模组文件会保留。": (
    "Delete “{0}”? Worlds and mod files will be kept.",
    "「{0}」を削除しますか？ワールドとファイルは残ります。",
  ),
  "无法载入": ("Can’t load", "読み込めません"),
  "请先选择可用的世界。": ("Select an available world first.", "使えるワールドを選んでください。"),
  "将用当前的 {0} 个模组和载入顺序覆盖「{1}」。": (
    "Replace “{1}” with the current {0} mods and load order.",
    "現在の {0} 件と読み込み順で「{1}」を上書きします。",
  ),
  "确认覆盖": ("Confirm overwrite", "上書きする"),
  "已载入，部分包不可用": ("Loaded with missing packs", "一部のパックがありません"),
  "{0}\n\n请安装相应版本或在右侧停用这些条目，再应用到世界。": (
    "{0}\n\nInstall the matching versions or disable these entries on the right before applying.",
    "{0}\n\n適用前に該当バージョンをインストールするか、右側で無効にしてください。",
  ),
  "已载入「{0}」，确认后点「应用到世界」": (
    "Loaded “{0}”. Choose Apply to world when ready.",
    "「{0}」を読み込みました。確認後にワールドに適用してください。",
  ),
  "当前配置已与「{0}」一致": ("Already matches “{0}”", "現在の設定は「{0}」と同じです"),
  "将备份「{0}」的配置，只写入有改动的包列表。": (
    "Back up “{0}” settings and save only the changed pack lists.",
    "「{0}」の設定をバックアップし、変更されたパック一覧だけを保存します。",
  ),
  "启用 {0} 项\n{1}": ("Enable {0}\n{1}", "有効化 {0} 件\n{1}"),
  "停用 {0} 项\n{1}": ("Disable {0}\n{1}", "無効化 {0} 件\n{1}"),
  "仅更改载入顺序或子包选项。": (
    "Only the load order or subpacks will change.",
    "読み込み順またはサブパックのみ変更します。",
  ),
  "停用行为包后，进入游戏可能丢失相关方块或物品。建议先用世界横幅右上角的归档按钮备份完整存档。": (
    "Disabling behavior packs can remove blocks or items when you enter the world. Back up the whole world first.",
    "ビヘイビアーパックを無効にすると、ブロックやアイテムが失われる場合があります。先にワールド全体をバックアップしてください。",
  ),
  "确认应用": ("Apply changes", "適用する"),
  "备份并写入世界配置": ("Backing up and saving settings", "設定をバックアップして保存中"),
  "存在不可用的包或依赖：\n{0}": (
    "Missing packs or dependencies\n{0}",
    "不足しているパックまたは依存関係\n{0}",
  ),
  "配置已写入，可从「备份与回收站」恢复": (
    "Settings saved. Restore from Backups & Trash.",
    "設定を保存しました。「バックアップ」から復元できます。",
  ),
  "无法选择文件": ("Can’t select files", "ファイルを選べません"),
  "请先应用当前调整，或将调整保存为预设并撤销后再替换文件。": (
    "Apply your changes or save a preset and undo them before replacing files.",
    "置き換える前に変更を適用するか、プリセットに保存して変更を取り消してください。",
  ),
  "账号、目录或库中记录已变更，已停止安装。": (
    "Account, folder or library changed. Install stopped.",
    "アカウント、フォルダー、ライブラリに変更があり、インストールを中止しました。",
  ),
  "正在备份旧包并替换文件": ("Backing up and replacing packs", "旧版をバックアップして置換中"),
  "正在安装整套模组": ("Installing all packs", "パック一式をインストール中"),
  "检查并安装模组文件": ("Checking and installing mods", "アドオンを確認してインストール中"),
  "替换完成": ("Replaced", "置換完了"),
  "{0}\n\n旧包已移到「备份与回收站」，原有启用顺序已保留。": (
    "{0}\n\nOld packs are in Backups & Trash. Load order was kept.",
    "{0}\n\n旧版をごみ箱に移動しました。読み込み順は維持されています。",
  ),
  "安装完成": ("Installed", "インストール完了"),
  "已安装 {0} 个模组": ("Mods installed  {0}", "{0} 件インストール済み"),
  "{0}\n\n要在「{1}」中一起启用吗？取消会保留安装文件。": (
    "{0}\n\nEnable these in “{1}”? Cancel to keep the files without enabling them.",
    "{0}\n\n「{1}」でまとめて有効にしますか？キャンセルしてもファイルは残ります。",
  ),
  "整套启用": ("Enable all", "まとめて有効化"),
  "已加入载入列表，确认后点「应用到世界」。": (
    "Added to load order. Choose Apply to world to save.",
    "読み込み順に追加しました。確認後にワールドに適用してください。",
  ),
  "请先处理当前调整": ("Resolve pending changes", "変更を確認してください"),
  "请先应用或撤销当前编辑，再卸载模组。": (
    "Apply or undo changes before removing a mod.",
    "削除する前に変更を適用するか、取り消してください。",
  ),
  "正在检查世界引用": ("Checking worlds", "使用中のワールドを確認中"),
  "\n仅移除「{0}」存档内的副本，保留其他世界和共享目录中的文件。": (
    "\nOnly the copy in “{0}” will be removed. Other worlds and shared files are kept.",
    "\n「{0}」のコピーのみ削除します。他のワールドと共有ファイルは残ります。",
  ),
  "\n将在以下 {0} 个世界中同时停用此模组，并逐个备份启用配置。": (
    "\nDisable this mod in the following {0} worlds and back up each pack list.",
    "\n次の {0} ワールドで無効にし、各ワールドの設定をバックアップします。",
  ),
  "\n停用行为包可能导致方块、物品或实体丢失。建议先备份完整存档。": (
    "\nRemoving behavior packs can cause loss of blocks, items or entities. Back up your world first.",
    "\nビヘイビアーパックを無効にするとブロック、アイテム、エンティティが失われる場合があります。先にバックアップしてください。",
  ),
  "\n只移走本机商城文件，保留库中的商品。": (
    "\nLocal store files will be removed. The item stays in your library.",
    "\nローカルファイルのみ削除します。商品はライブラリに残ります。",
  ),
  "\n整套文件移至回收站。恢复文件后需要重新启用。": (
    "\nAll packs move to Trash. Enable them again after restoring.",
    "\nパック一式をごみ箱に移します。復元後は再度有効にしてください。",
  ),
  "删除整套模组": ("Remove mod", "アドオン一式を削除"),
  "移至回收站": ("Move to Trash", "ごみ箱に移動"),
  "从 {0} 个世界卸载": ("Remove from {0} worlds", "{0} ワールドから削除"),
  "「{0}」已移至回收站{1}": ("“{0}” moved to Trash{1}", "「{0}」をごみ箱に移動しました{1}"),
  "，已在 {0} 个世界中停用": (", disabled in {0} worlds", "（{0} ワールドで無効化）"),
  "正在备份完整世界": ("Backing up world", "ワールド全体をバックアップ中"),
  "完整备份已创建": ("World backup created", "バックアップ完了"),
  "存档文件已保存到\n{0}\n\n包含磁盘上的世界文件和世界内置包。共享模组和商店内容需另行保留。": (
    "Saved to\n{0}\n\nIncludes the world and embedded packs. Keep shared and store packs separately.",
    "保存先\n{0}\n\nワールドと内蔵パックを含みます。共有パックとストア商品は別途保管してください。",
  ),
  "打开目录": ("Open folder", "フォルダーを開く"),
  "「{0}」有多份同 ID 的文件，请先核对本机目录。": (
    "Multiple copies of “{0}” have the same ID. Check your folders.",
    "「{0}」に同じ ID のコピーが複数あります。フォルダーを確認してください。",
  ),
  "「{0}」位于{1}目录，类型不符或文件受保护，不能自动替换。": (
    "“{0}” in {1} is protected or has a different type. Automatic replacement is unavailable.",
    "「{1}」の「{0}」は保護されているか種類が異なるため自動置換できません。",
  ),
  "「{0}」来自市场。请在「我的库」更新，不能用外部文件覆盖。": (
    "“{0}” is a Marketplace pack. Update it from My Library. External files cannot overwrite it.",
    "「{0}」はマーケットの商品です。マイライブラリから更新してください。外部ファイルでは上書きできません。",
  ),
  "「{0}」需要配套更新，请同时选择行为包和资源包。": (
    "Select both behavior and resource packs to update “{0}”.",
    "「{0}」の更新には両方のパックを選んでください。",
  ),
  "安装目录已被其他文件占用，请先检查本机文件。": (
    "The install folder is occupied. Check local files.",
    "インストール先に別のファイルがあります。確認してください。",
  ),
  "「{0}」的配置无法核对，未替换文件。": (
    "Can’t verify settings for “{0}”. No files replaced.",
    "「{0}」の設定を確認できないため、置換していません。",
  ),
  "「{0}」也被其他游戏账号或全局资源使用。请先在那里停用，避免破坏其他配置。": (
    "“{0}” is used by another account or global resources. Disable it there first.",
    "「{0}」は別のアカウントまたはグローバルリソースで使用中です。先にそちらで無効にしてください。",
  ),
  "模板版本或商城目录无法核对。": (
    "Can’t verify template version or store folder.",
    "テンプレートのバージョンかストアのフォルダーを確認できません。",
  ),
  "本机已经有这份模板，请刷新后查看。": (
    "Template already installed. Refresh the list.",
    "導入済みのテンプレートです。再読み込みしてください。",
  ),
  "需要一份独立世界模板。": ("Select a standalone world template.", "単独のワールドテンプレートが必要です。"),
  "世界模板的 ID 或版本与商城资料不符，未安装。": (
    "Template ID or version differs from the store listing. Install stopped.",
    "テンプレートの ID またはバージョンが商品と異なるため中止しました。",
  ),
  "无法读取或写入世界模板，原存档未改动。": (
    "Can’t read or write the template. Worlds unchanged.",
    "テンプレートを読み書きできません。ワールドは変更されていません。",
  ),
  "未找到基岩版商城目录，请先检查游戏目录。": (
    "Store folder missing. Check your game folder.",
    "ストアフォルダーがありません。ゲームフォルダーを確認してください。",
  ),
  "包标识缺失或重复。": ("Missing or duplicate pack IDs.", "パック ID が不足または重複しています。"),
  "有模组清单无法读取，请先检查读取提示。": (
    "Some manifests are unreadable. Check scan warnings.",
    "読めないマニフェストがあります。警告を確認してください。",
  ),
  "本机模组与列表记录不一致，请刷新后再试。": (
    "Local mods differ from the list. Refresh and retry.",
    "ローカルと一覧が異なります。再読み込みしてください。",
  ),
  "本机模组或使用它的世界已发生变化，请刷新后重试。": (
    "Local mods or worlds changed. Refresh and retry.",
    "アドオンかワールドが変更されました。再読み込みしてください。",
  ),
  "下载的包数量与确认时不一致，未安装。": (
    "Pack count changed since confirmation. Install stopped.",
    "確認時とパック数が異なるため中止しました。",
  ),
  "包 ID 或类型与确认时不一致，未安装。": (
    "Pack ID or type changed since confirmation. Install stopped.",
    "確認時と ID または種類が異なるため中止しました。",
  ),
  "{0}的实际版本 v{1} 与商城标注的 v{2} 不一致，未安装。": (
    "{0} is v{1}, but the store lists v{2}. Install stopped.",
    "{0} は v{1} で、ストア記載の v{2} と異なるため中止しました。",
  ),
  "商城未提供版本，下载后发现会降级，已保留原文件。": (
    "No version was listed. The downloaded version is older. Original files kept.",
    "バージョン未記載で、取得したファイルは旧版でした。元のファイルを残しました。",
  ),
  "下载内容与已确认的更新不符，未替换。": (
    "Download differs from the approved update. No files replaced.",
    "承認した更新と異なるため置換していません。",
  ),
  "退出当前账号？": ("Sign out?", "ログアウトしますか？"),
  "将删除当前游戏目录的加密登录凭证和商城清单缓存。模组、存档、预设以及浏览器里的登录状态会保留。": (
    "Delete encrypted sign-in data and cached listings for this folder. Mods, worlds, presets and browser sign-ins are kept.",
    "このフォルダーの暗号化された認証情報と一覧キャッシュを削除します。アドオン、ワールド、プリセット、ブラウザーのログイン状態は残ります。",
  ),
  "退出并清除": ("Sign out and clear", "ログアウトして消去"),
  "使用默认浏览器授权 Xbox 登录。自动登录需要微软的离线访问权限，不保存密码。": (
    "Verify Xbox in the default browser. Auto sign-in requires offline access. Passwords are never saved.",
    "既定のブラウザーで Xbox を認証します。自動ログインにはオフラインアクセスが必要です。パスワードは保存しません。",
  ),
  "应用程序（客户端）ID": ("Application (client) ID", "アプリケーション（クライアント）ID"),
  "填写方块仓在 Microsoft Entra 中注册的应用 ID": (
    "Enter your BlockDock app ID from Microsoft Entra",
    "Microsoft Entra に登録した BlockDock のアプリ ID",
  ),
  "请输入有效的应用 ID，不能填写邮箱、密码或密钥。": (
    "Enter a valid app ID. Never enter email, password or secret.",
    "有効なアプリ ID を入力してください。メール、パスワード、シークレットは入力しないでください。",
  ),
  "在此电脑记住公开的应用 ID": (
    "Remember the public app ID on this PC",
    "この PC に公開アプリ ID を保存",
  ),
  "加密保存登录，自动续期并缓存商城清单": (
    "Encrypt sign-in, renew automatically and cache the library",
    "ログインを暗号化して自動更新し、ライブラリを保存",
  ),
  "保存在当前 Windows 用户下，重启和升级后仍有效。共享电脑可取消勾选。": (
    "Saved under this Windows user across restarts and updates. Uncheck on a shared PC.",
    "この Windows ユーザーに保存し、再起動・更新後も維持します。共有 PC ではチェックを外してください。",
  ),
  "基岩版版本": ("Bedrock version", "統合版バージョン"),
  "应用 ID 从哪里获取？": ("Where do I find the app ID?", "アプリ ID の確認方法"),
  "在 Microsoft Entra 管理中心的「应用注册」中选择或注册自己的应用，从「概述」复制应用程序 ID。应用需支持个人微软账户，并在「身份验证」中允许公共客户端流。":
      (
        "In Microsoft Entra, open App registrations. Select or register your app and copy the Application ID from Overview. Support personal accounts and allow public client flows under Authentication.",
        "Microsoft Entra の「アプリの登録」でアプリを選択または登録し、「概要」からアプリケーション ID をコピーします。個人アカウントに対応させ、「認証」でパブリック クライアント フローを許可してください。",
      ),
  "普通应用注册不保证能访问 Xbox 和 Minecraft 商城。只使用获准用于本应用的 ID。无需客户端密钥。": (
    "Registration alone does not guarantee Xbox or Marketplace access. Use an ID approved for this app. No secret is needed.",
    "登録だけで Xbox やマーケットプレイスにアクセスできるとは限りません。このアプリで承認された ID を使用してください。シークレットは不要です。",
  ),
  "高级设置": ("Advanced settings", "詳細設定"),
  "使用默认登录": ("Use default sign-in", "標準のログインに戻る"),
  "用默认浏览器登录": ("Sign in with browser", "ブラウザーでログイン"),
  "请在微软官网输入方块仓显示的代码，核对应用名称后，用自己的微软账号授权。": (
    "Enter the code shown in BlockDock on the Microsoft website. Check the app name before authorizing with your own account.",
    "Microsoft の公式サイトで BlockDock に表示されたコードを入力し、アプリ名を確認してからご自身のアカウントで許可してください。",
  ),
  "用自己的微软账号登录，在「我的库」中查看尚未下载的附加包。": (
    "Sign in with your Microsoft account to see add-ons you haven't downloaded in My Library.",
    "ご自身の Microsoft アカウントでログインすると、未ダウンロードのアドオンもマイライブラリに表示されます。",
  ),
  "请求登录代码": ("Get sign-in code", "コードを取得"),
  "未能保存应用 ID，本次仍可登录": (
    "Couldn’t save ID. You can still sign in.",
    "ID を保存できません。ログインは可能です。",
  ),
  "应用 ID 保存路径无效，本次仍可登录": (
    "Invalid ID file path. You can still sign in.",
    "ID の保存先が無効です。ログインは可能です。",
  ),
  "正在申请登录代码": ("Requesting code", "コードを取得中"),
  "请在微软官网确认登录": ("Confirm on Microsoft’s site", "Microsoft のサイトで確認"),
  "微软已授权，正在连接 Xbox 和基岩版": ("Connecting to Xbox and Bedrock", "Xbox と統合版に接続中"),
  "正在同步库": ("Syncing library", "ライブラリを同期中"),
  "正在自动登录并续期": ("Signing in and renewing", "自動ログインと更新中"),
  "连接你的微软账户": ("Connect your Microsoft account", "Microsoft アカウントを連携"),
  "请在默认浏览器中打开 {0}，核对账号和应用名称后输入上方代码。请勿分享代码。完成后回到方块仓。": (
    "Open {0} in your default browser. Verify the account and app name, then enter the code above. Keep it private and return to BlockDock.",
    "既定のブラウザーで {0} を開き、アカウントとアプリ名を確認して上のコードを入力してください。コードは共有せず、完了後に BlockDock に戻ってください。",
  ),
  "账户服务正在响应，无需启动游戏。": (
    "Waiting for the account service. No game launch needed.",
    "アカウントサービスの応答を待っています。ゲームの起動は不要です。",
  ),
  "登录后可在库中查看尚未下载的附加包。首次连接需要应用 ID 和 Xbox 服务权限。": (
    "View undownloaded add-ons in Library. An app ID and Xbox access are required.",
    "未取得のアドオンをライブラリで確認できます。初回はアプリ ID と Xbox の許可が必要です。",
  ),
  "用默认浏览器验证": ("Verify in browser", "ブラウザーで認証"),
  "打开 Xbox 官网": ("Open Xbox", "Xbox を開く"),
  "退出登录": ("Sign out", "ログアウト"),
  "取消登录": ("Cancel sign-in", "ログインを中止"),
  "重新同步": ("Sync again", "再同期"),
  "清除登录记录": ("Clear sign-in", "ログイン情報を消去"),
  "配置并登录": ("Set up and sign in", "設定してログイン"),
  "重新登录": ("Sign in again", "再ログイン"),
  "检查登录设置": ("Check sign-in settings", "ログイン設定を確認"),
  "正在核对本机版本": ("Checking local versions", "ローカル版を確認中"),
  "发现 {0} 项更新": ("Updates found  {0}", "{0} 件の更新があります"),
  "未发现可用更新": ("No updates found", "更新はありません"),
  "当前显示缓存。{0}": ("Showing cache. {0}", "キャッシュを表示中。{0}"),
  "正在检查更新…": ("Checking updates…", "更新を確認中…"),
  "商城请求受限，已暂停同步 5 分钟（HTTP 429）。": (
    "Marketplace rate limit reached. Sync paused for 5 minutes (HTTP 429).",
    "マーケットプレイスの要求制限に達したため、同期を5分間停止しました（HTTP 429）。",
  ),
  "正在同步库…": ("Syncing library…", "ライブラリを同期中…"),
  "可更新 {0}": ("Updates {0}", "更新 {0}"),
  "检查更新": ("Check for updates", "更新を確認"),
  "本次服务查询没有返回商品。请确认登录的是正确的微软账户。": (
    "No items returned. Check your Microsoft account.",
    "商品が返されませんでした。Microsoft アカウントを確認してください。",
  ),
  "暂无可用更新。": ("No updates available.", "更新はありません。"),
  "暂无可显示的模组。装扮、礼包和待核对的商品在「其它」中。": (
    "No mods to show. See Other for cosmetics, bundles and unverified items.",
    "アドオンはありません。衣装やバンドル、未確認の項目は「その他」にあります。",
  ),
  "当前筛选下没有匹配的商品。": ("No matching items.", "該当する商品はありません。"),
  "下载方式": ("Options", "入手方法"),
  "版本对比": ("Compare versions", "バージョン比較"),
  "版本与重装": ("Versions & reinstall", "バージョンと再インストール"),
  "商品 ID   {0}": ("Item ID   {0}", "商品 ID   {0}"),
  "未知": ("Unknown", "不明"),
  "作者   {0}": ("Creator   {0}", "作者   {0}"),
  "商城名称   {0}": ("Store name   {0}", "ストア名   {0}"),
  "所属礼包   {0}": ("Bundle   {0}", "バンドル   {0}"),
  "已单独识别礼包中的模组。可用礼包名搜索对应模组。": (
    "Bundle mods are listed individually. Search by bundle or mod name.",
    "バンドル内のアドオンを個別に表示しています。どちらの名前でも検索できます。",
  ),
  "未取得独立商品资料，暂时无法核对更新。": (
    "Individual listing unavailable. Can’t check updates.",
    "個別情報がないため更新を確認できません。",
  ),
  "商品类型   {0}": ("Type   {0}", "種類   {0}"),
  "本机状态   {0}": ("Local status   {0}", "ローカル状態   {0}"),
  "在「模组库 → 外部」找到了相同包 ID。导入文件的版本和商城版本可能不同。": (
    "External mods share these pack IDs. Imported versions may differ from the store.",
    "外部アドオンに同じパック ID があります。インポートした版とストア版が異なる場合があります。",
  ),
  "本机模板目录   {0}": ("Template folder   {0}", "テンプレート先   {0}"),
  "附带的皮肤由基岩版管理，不参与模组下载和更新。": (
    "Included skins are managed separately in Minecraft.",
    "付属スキンはゲーム内で別途管理されます。",
  ),
  "\n模组包 ID\n{0}": ("\nPack IDs\n{0}", "\nパック ID\n{0}"),
  "{0}  当前版本 v{1}": ("{0}  Current v{1}", "{0}  現在 v{1}"),
  "\n版本对比{0}": ("\nVersions{0}", "\nバージョン比較{0}"),
  "（上次同步）": (" (last sync)", "（前回の同期）"),
  "{0}  本机 {1}  →  商城 {2}": (
    "{0}  Local {1}  →  Store {2}",
    "{0}  ローカル {1}  →  ストア {2}",
  ),
  "未匹配": ("Not found", "未検出"),
  "未提供": ("Unavailable", "情報なし"),
  "可在方块仓下载并校验整套模组。使用权由基岩版核验。": (
    "BlockDock can download and verify the full set. Minecraft checks access.",
    "BlockDock で一式を取得して検証できます。利用権はゲームが確認します。",
  ),
  "按容量从大到小": ("Size  largest first", "容量の大きい順"),
  "按容量从小到大": ("Size  smallest first", "容量の小さい順"),
  "整套模组的本机占用": ("Total installed size", "インストール済みの合計サイズ"),
  "回收站中的整套大小": ("Total size in Trash", "ごみ箱内の合計サイズ"),
  "整套下载量（含已缓存文件）": (
    "Full download size including cached files",
    "ダウンロード総量（キャッシュ分を含む）",
  ),
  "大小未知": ("Size unknown", "容量不明"),
  "正在读取模组容量…": ("Checking mod sizes…", "アドオンの容量を確認中…"),
  "返回我的库": ("Back to My Library", "マイライブラリに戻る"),
  "返回已安装": ("Back to Installed", "導入済みに戻る"),
  "当前列表合计。已安装按本机占用，未安装按整套下载量。≥ 表示只统计了已知大小。": (
    "Total for this list. Installed items use disk size, others use full download size. ≥ excludes unknown sizes.",
    "表示中の合計。導入済みは使用容量、未導入はダウンロード総量です。≥ は容量不明の項目を除きます。",
  ),
  "打开模板目录": ("Open template", "テンプレートを開く"),
  "本机详情": ("Local details", "詳細"),
  "详情": ("Details", "詳細"),
  "下载模板": ("Get template", "テンプレート取得"),
  "下载并安装": ("Install", "インストール"),
  "更新": ("Update", "更新"),
  "核对文件": ("Check files", "ファイルを確認"),
  "查看预计大小和版本，确认后再下载安装": (
    "Review size and versions before downloading",
    "容量とバージョンを確認してダウンロード",
  ),
  "先对比各包版本，确认后再下载": ("Compare versions before downloading", "バージョンを比較してダウンロード"),
  "查看下载条件和市场商品页": (
    "View requirements and Marketplace listing",
    "入手条件とマーケットの商品ページを見る",
  ),
  "可直装": ("Direct install", "直接インストール可"),
  "目录未同步": ("Sync required", "要同期"),
  "商城未提供直装文件": ("No direct download", "直接取得不可"),
  "缺少下载链接": ("No download link", "リンクなし"),
  "文件来源未确认": ("Unverified source", "配布元が未確認"),
  "附件格式不支持": ("Unsupported format", "未対応の形式"),
  "游戏版本不匹配": ("Game version mismatch", "ゲーム版が不一致"),
  "附件过多": ("Too many files", "ファイル数超過"),
  "未读取到该商品的目录详情。请先重新同步库。": (
    "Listing unavailable. Sync your library again.",
    "商品情報がありません。ライブラリを再同期してください。",
  ),
  "商城附件超过 100 个，无法安全确认安装范围。": (
    "Over 100 files listed. Can’t determine what to install safely.",
    "ファイルが 100 件を超え、インストール範囲を確認できません。",
  ),
  "商城列出了附件，但未提供可用的 HTTPS 文件链接。": (
    "The listing has files but no usable HTTPS links.",
    "ファイルはありますが、有効な HTTPS リンクがありません。",
  ),
  "商城只返回了商品信息，没有提供可直接下载的模组文件。": (
    "Only listing details returned. No direct download is available.",
    "商品情報のみで、直接ダウンロードできるファイルはありません。",
  ),
  "{0} 至 {1}": ("{0} to {1}", "{0} ～ {1}"),
  "不限": ("Any", "制限なし"),
  "未能解析兼容范围": ("Unrecognized version range", "対応範囲が不明"),
  "优化版要求 {0} 或更高": (
    "Optimized build requires {0} or newer",
    "最適化版には {0} 以上が必要です",
  ),
  "当前配置为基岩版 {0}，未找到兼容附件。商城标注的范围为 {1}。": (
    "No compatible files for Bedrock {0}. Store range is {1}.",
    "統合版 {0} 対応のファイルがありません。対応範囲は {1} です。",
  ),
  "附件类型或扩展名无法识别为可安装的模组包。": (
    "File type or extension is unsupported for installation.",
    "種類または拡張子がインストールに対応していません。",
  ),
  "商城返回的链接不符合 HTTPS 文件来源检查，已停止直装。": (
    "Download failed the HTTPS origin check. Install stopped.",
    "HTTPS 配布元の検証に失敗したため中止しました。",
  ),
  "商城没有提供可用的下载链接。": (
    "No usable download link was provided.",
    "使用できるリンクがありません。",
  ),
  "这个商品的附件过多，请通过游戏安装。": (
    "Too many files. Install in Minecraft.",
    "ファイルが多すぎます。ゲーム内で導入してください。",
  ),
  "方块仓访问当前直装链接时收到 HTTP {0}。游戏内可能仍可下载。若已在游戏中安装，请检查本机文件。": (
    "Direct link returned HTTP {0}. Try downloading in Minecraft, or refresh local files if installed.",
    "直接リンクが HTTP {0} を返しました。ゲーム内で取得するか、導入済みならローカルを再確認してください。",
  ),
  "商城文件地址未通过检查。": ("Store URL failed validation.", "ストア URL の検証に失敗しました。"),
  "下载项目已变化，请重新确认。": (
    "Download changed. Confirm again.",
    "ダウンロード内容が変わりました。再確認してください。",
  ),
  "本次安装文件总大小超过 1 GB。": (
    "Installation exceeds 1 GB.",
    "インストール容量が 1 GB を超えています。",
  ),
  "文件服务返回 HTTP {0}。请重新同步库，或通过游戏安装。": (
    "HTTP {0}. Sync the library again or install in Minecraft.",
    "HTTP {0}。ライブラリを再同期するかゲーム内で導入してください。",
  ),
  "本次下载总大小超过 1 GB。": ("Download exceeds 1 GB.", "ダウンロード容量が 1 GB を超えています。"),
  "文件不是可安装的模组压缩包，请通过基岩版下载。": (
    "Invalid mod archive. Install in Minecraft.",
    "アーカイブが無効です。ゲーム内で導入してください。",
  ),
  "下载不完整，请稍后重试。": (
    "Incomplete download. Retry later.",
    "ダウンロード未完了です。後で再試行してください。",
  ),
  "写入失败，请检查磁盘空间与目录权限。": (
    "Write failed. Check disk space and folder access.",
    "書き込み失敗。空き容量と権限を確認してください。",
  ),
  "下载中断或模组包无法读取。请重新同步后再试。": (
    "Download interrupted or unreadable. Sync and retry.",
    "ダウンロードの中断または読み取りエラーです。再同期してください。",
  ),
  "游戏目录": ("Game folder", "ゲームフォルダー"),
  "未检测到本地账号。选择账号下的 com.mojang 或 minecraftWorlds 文件夹。": (
    "No local account found. Select its com.mojang or minecraftWorlds folder.",
    "ローカルアカウントがありません。com.mojang または minecraftWorlds を選択してください。",
  ),
  "共享模组目录": ("Shared mods", "共有フォルダー"),
  "选择其他目录": ("Choose folder", "別のフォルダーを選択"),
  "打开管理器数据目录": ("Open app data", "アプリデータを開く"),
  "新版基岩版请选数字账号目录下的 com.mojang。管理器会自动关联 Shared 中的模组。": (
    "For newer Bedrock versions select com.mojang under the numeric account folder. Shared mods are linked automatically.",
    "新しい統合版では数字のアカウントフォルダー内の com.mojang を選んでください。Shared は自動連携します。",
  ),
  "目录选择失败": ("Folder selection failed", "フォルダー選択失敗"),
  "载入": ("Load", "読み込み"),
  "恢复": ("Restore", "復元"),
  "永久删除整套文件": ("Delete all packs permanently", "パック一式を完全に削除"),
  "备份与回收站": ("Backups & Trash", "バックアップ"),
  "配置备份  {0}": ("Settings  {0}", "設定  {0}"),
  "回收站  {0}": ("Trash  {0}", "ごみ箱  {0}"),
  "完整存档": ("World files", "ワールド全体"),
  "当前世界  {0}\n写入前自动备份两个包列表。载入后需点「应用到世界」。": (
    "World  {0}\nBoth lists are backed up before saving. Choose Apply to world after loading.",
    "ワールド  {0}\n保存前に両方の一覧をバックアップします。読み込み後に適用してください。",
  ),
  "未选择": ("None", "未選択"),
  "还没有配置备份": ("No backups yet", "バックアップなし"),
  "第一次修改世界的包列表后会显示在这里。": (
    "Your first change to a world’s pack lists creates a backup.",
    "初めてパック一覧を変更した時に作成されます。",
  ),
  "{0}  启用列表与顺序": ("{0}  Packs and load order", "{0}  パックと読み込み順"),
  "回收站是空的": ("Trash is empty", "ごみ箱は空です"),
  "可在此恢复整套模组。": ("Restore complete mods here.", "ここでアドオン一式を復元できます。"),
  "回收站仍占用磁盘空间。右侧垃圾桶可永久清除整套文件。": (
    "Trash uses disk space. Use the bin icon to permanently delete a mod.",
    "ごみ箱も容量を使います。右のアイコンから完全に削除できます。",
  ),
  "将当前世界的磁盘文件打包成 .mcworld。进入游戏前保留一份完整存档，便于在停用行为包后找回原有方块、物品和进度。": (
    "Archive the world as a .mcworld file. A full backup can restore blocks, items and progress after disabling behavior packs.",
    "ワールドを .mcworld にまとめます。ビヘイビアーパックの無効化で失ったブロック、アイテム、進行状況を復元できます。",
  ),
  "备份当前世界": ("Back up world", "ワールドをバックアップ"),
  "打开完整备份目录": ("Open backups", "バックアップを開く"),
  "配置备份": ("Settings backup", "設定バックアップ"),
  "将从回收站彻底删除「{0}」的 {1} 个包。此操作不可撤销。": (
    "Permanently delete all {1} packs in “{0}”? This can’t be undone.",
    "「{0}」の {1} パックを完全に削除します。元に戻せません。",
  ),
  "永久删除": ("Delete forever", "完全に削除"),
  "清理回收站文件": ("Emptying Trash", "ごみ箱を整理中"),
  "已清理「{0}」的文件": ("Deleted “{0}”", "「{0}」を削除しました"),
  "恢复整套模组": ("Restoring mod", "アドオンを復元中"),
  "已恢复 {0}": ("Restored {0}", "{0} を復元しました"),
  "无法读取备份": ("Can’t read backup", "バックアップを読み取れません"),
  "模组详情": ("Mod details", "詳細"),
  "打开{0}目录": ("Open {0} folder", "{0}を開く"),
  "依赖包": ("Dependencies", "依存パック"),
  "子包选项": ("Subpacks", "サブパック"),
  "启用后可调整子包": ("Enable to select subpacks", "有効化後にサブパックを選べます"),
  "游戏默认": ("Game default", "ゲーム既定"),
  "这套文件保存在「{0}」中。启用、停用和删除仅影响这个世界的副本。": (
    "Stored in “{0}”. Changes and removal affect only this world’s copy.",
    "「{0}」内に保存されています。変更や削除はこのワールドのコピーのみが対象です。",
  ),
  "当前世界": ("Current world", "現在のワールド"),
  "这套文件位于{0}目录，可在「模组库 → 外部」找到。": (
    "Files in {0} are listed under Mods → External.",
    "{0} のファイルは「アドオン → 外部」に表示されます。",
  ),
  "文件来自商城目录，可能包含免费或订阅内容。购买状态以游戏内为准。": (
    "Store files can include free or subscription content. Check ownership in Minecraft.",
    "無料やサブスクの商品も含まれます。購入状況はゲーム内で確認してください。",
  ),
  "模板引用": ("Template reference", "テンプレート参照"),
  "此世界引用了模板包，版本取自存档。未找到独立文件，无法单独安装或复制。": (
    "This world references a template pack. The version comes from the save. No separate files were found to install or copy.",
    "このワールドはテンプレートのパックを参照しています。バージョンはセーブデータのものです。単独で導入・コピーできるファイルは見つかりませんでした。",
  ),
  "模板附带的文件仅在此世界使用。": (
    "Template files only apply to this world.",
    "このワールド専用のテンプレートファイルです。",
  ),
  "未找到对应文件。管理器会保留原有引用，除非你主动停用或替换。": (
    "Missing files. References are kept unless disabled or replaced.",
    "ファイルがありません。無効化または置換まで参照を保持します。",
  ),
  "确定": ("OK", "決定"),
  "请填写世界名称": ("Enter a world name", "ワールド名を入力してください"),
  "该名称已存在，请换一个名称": ("Choose a different name", "別の名前を選んでください"),
  "种子需为 64 位整数，也可以留空": (
    "Use a 64-bit integer or leave blank",
    "64 ビット整数を入力するか空欄にしてください",
  ),
  "新建世界": ("New world", "新規ワールド"),
  "普通世界（不使用模板）": ("Standard world (no template)", "通常のワールド（テンプレートなし）"),
  "用模板创建": ("Use template", "テンプレートで作成"),
  "{0}  请在游戏内创建": ("{0}  Create in Minecraft", "{0}  ゲーム内で作成"),
  "按模板生成地形并自动启用配套包。预设中的同版本包会保留原顺序。首次进入时由游戏验证使用权。": (
    "Uses the template’s terrain and packs. Matching packs keep their preset order. Minecraft checks access when you first enter.",
    "テンプレートの地形と付属パックを使用します。同じバージョンのパックはプリセットの順序を保持します。初回プレイ時にゲームが利用権を確認します。",
  ),
  "世界模板已移除或版本已更改，请刷新后重试。": (
    "The template was removed or updated. Refresh and try again.",
    "テンプレートが削除または更新されました。再読み込みしてください。",
  ),
  "此模板需要在基岩版中创建世界。": (
    "Create a world from this template in Minecraft Bedrock.",
    "このテンプレートは統合版のゲーム内で使用してください。",
  ),
  "模板的默认包列表不完整，请在游戏内检查模板。": (
    "Required template packs are missing. Check the template in Minecraft.",
    "テンプレートの必須パックが不足しています。ゲーム内で確認してください。",
  ),
  "预设与模板需要同一包的不同版本，请更换预设或更新模板。": (
    "The preset and template require different versions of the same pack. Choose another preset or update the template.",
    "プリセットとテンプレートで必要なパックのバージョンが異なります。プリセットを変更するかテンプレートを更新してください。",
  ),
  "无法安全读取此模板的世界设置，请在基岩版中创建。": (
    "Unable to use these template settings. Create the world in Minecraft Bedrock.",
    "このテンプレートの設定を使用できません。統合版のゲーム内で作成してください。",
  ),
  "世界名称": ("World name", "ワールド名"),
  "给新世界起个名字": ("Name your world", "名前を入力"),
  "游戏模式": ("Game mode", "ゲームモード"),
  "生存": ("Survival", "サバイバル"),
  "创造": ("Creative", "クリエイティブ"),
  "地形": ("Terrain", "地形"),
  "无限": ("Infinite", "無限"),
  "平坦": ("Flat", "フラット"),
  "难度": ("Difficulty", "難易度"),
  "和平": ("Peaceful", "ピース"),
  "简单": ("Easy", "イージー"),
  "普通": ("Normal", "ノーマル"),
  "困难": ("Hard", "ハード"),
  "世界种子": ("World seed", "シード値"),
  "留空随机": ("Leave blank for a random seed", "空欄でランダム"),
  "模组预设": ("Mod presets", "プリセット"),
  "不使用预设": ("No preset", "なし"),
  "无敌模式": ("Cheats", "チート"),
  "使用作弊设置自定义游戏": (
    "Customize your game with cheat settings",
    "チート設定でゲームをカスタマイズ",
  ),
  "开启后会禁用本世界的成就。": (
    "Enabling cheats disables achievements in this world.",
    "有効にするとこのワールドの実績が無効になります。",
  ),
  "离线创建为实验功能。首次进入时由游戏生成地形。预设支持已安装的共享包、开发包和独立市场包。": (
    "Offline creation is experimental. Minecraft generates terrain on first entry. Presets support installed shared, development and standalone Marketplace packs.",
    "オフライン作成は試験機能です。地形は初回プレイ時に生成されます。導入済みの共有・開発パックとマーケットプレイスの単体パックを使用できます。",
  ),
  "创造模式会禁用本世界的成就。": (
    "Creative mode disables achievements in this world.",
    "クリエイティブではこのワールドの実績が無効になります。",
  ),
  "创建世界": ("Create world", "作成"),
  "部分预设内容无法带入新世界": ("Some preset packs are unavailable", "一部のパックを使えません"),
  "模板专属": ("Template only", "テンプレート専用"),
  "世界专属": ("World only", "ワールド専用"),
  "未找到对应版本": ("Version not found", "該当バージョンなし"),
  "仅限全局": ("Global only", "グローバル専用"),
  "缺少依赖": ("Missing dependency", "依存パック不足"),
  "将跳过以下包，原预设会保留。\n\n{0}\n\n继续创建将启用 {1} 个可用包。": (
    "The following packs will be skipped. Your preset will stay unchanged.\n\n{0}\n\nContinue to enable {1} available packs.",
    "以下のパックを除外します。元のプリセットは保持されます。\n\n{0}\n\n続行すると使用可能な {1} パックを有効にします。",
  ),
  "继续": ("Continue", "続ける"),
  "交给游戏导入": ("Import in Minecraft", "ゲームでインポート"),
  "已请求游戏导入": ("Import requested", "インポートをリクエストしました"),
  "请手动导入世界": ("Import the world manually", "手動でインポートしてください"),
  "完成并刷新": ("Done and refresh", "完了して更新"),
  "可以回到游戏主菜单，选择「交给游戏导入」，将新世界导入游戏当前使用的账号。\n\n选择「继续」可返回原配置。若要直接写入存档，请先保存并退出基岩版游戏或关闭服务端，再点击「创建世界」。":
      (
        "Return to the game’s main menu, then choose Import in Minecraft to import the world into the active game account.\n\nChoose Continue to return to your settings. To create the world directly, save and exit Bedrock or stop the server, then click Create world.",
        "ゲームのメインメニューに戻って「ゲームでインポート」を選ぶと、プレイ中のアカウントに取り込めます。\n\n「続ける」で元の設定に戻ります。直接保存する場合はゲームを保存して終了するかサーバーを停止し、再度「作成」を押してください。",
      ),
  "请在游戏中确认导入结果。如果没有响应，请从游戏的「世界」页选择「导入世界」，打开下方文件。导入成功后再刷新列表。": (
    "Check the result in Minecraft. If nothing happens, choose Import world on the Worlds tab and select the file below. Refresh the list once the import succeeds.",
    "ゲーム内で結果を確認してください。反応しない場合は「ワールド」タブの「インポート」で下のファイルを選択し、完了後に一覧を更新してください。",
  ),
  "用可用包创建": ("Use available packs", "使えるパックで作成"),
  "正在创建世界文件": ("Creating world files", "ワールド作成中"),
  "已创建「{0}」，首次进入时将生成地形": (
    "Created “{0}”. Terrain generates on first entry.",
    "「{0}」を作成しました。初回プレイ時に地形が生成されます。",
  ),
  "缺少账户或目录信息。": ("Missing account or folder.", "アカウントまたはフォルダー情報がありません。"),
  "下载缓存已变更或无法读取，请重新核对下载量后重试。": (
    "Cache changed or unreadable. Review download size again.",
    "キャッシュに変更またはエラーがあります。容量を再確認してください。",
  ),
  "无法检查游戏进程，已暂停文件写入。": (
    "Can’t check if Minecraft is running. Writes paused.",
    "ゲームの起動状態を確認できないため書き込みを停止しました。",
  ),
  "无法获取游戏状态。": ("Can’t check game status.", "ゲームの状態を取得できません。"),
  "不支持此文件名：{0}": ("Unsupported filename  {0}", "未対応のファイル名  {0}"),
  "安装批次过大，请分批安装。单个文件上限 512 MB，解包总量上限 2 GB。": (
    "Split this batch. Limit 512 MB per file and 2 GB extracted.",
    "分割してください。1 ファイル 512 MB、展開後合計 2 GB までです。",
  ),
  "单个压缩包大小上限为 1 GB。": ("Archive exceeds 1 GB.", "アーカイブが 1 GB を超えています。"),
  "模组包内包含链接，已取消。": ("Archive contains links. Cancelled.", "リンクが含まれるため中止しました。"),
  "商城包包含不支持的可执行文件，已停止安装。": (
    "Executable file in store pack. Install stopped.",
    "実行ファイルが含まれるため中止しました。",
  ),
  "压缩包内的路径冲突：{0}": ("Conflicting archive path  {0}", "パスの競合  {0}"),
  "压缩内容不完整：{0}": ("Incomplete entry  {0}", "不完全なファイル  {0}"),
  "模组嵌套层级过多。": ("Too many nested folders.", "階層が深すぎます。"),
  "这是世界存档，请选择模组文件。": (
    "This is a world. Select a mod file.",
    "ワールドデータです。アドオンを選んでください。",
  ),
  "商城包的签名或内容清单不完整，请通过游戏安装。": (
    "Incomplete signature or contents. Install in Minecraft.",
    "署名かコンテンツ一覧が不完全です。ゲーム内で導入してください。",
  ),
  "请使用游戏安装带签名或受保护的内容。": (
    "Install signed or protected content in Minecraft.",
    "署名・保護付きのコンテンツはゲーム内で導入してください。",
  ),
  "选择的文件夹根目录需要包含 manifest.json。": (
    "Select a folder containing manifest.json at its root.",
    "直下に manifest.json があるフォルダーを選んでください。",
  ),
  "请选择单独的模组目录。": ("Select a single mod folder.", "個別のアドオンフォルダーを選んでください。"),
  "模组内含文件链接。": ("Mod contains file links.", "ファイルリンクが含まれます。"),
  "支持 .mcpack、.mcaddon 和 .zip 文件。": (
    "Use .mcpack, .mcaddon or .zip files.",
    ".mcpack、.mcaddon、.zip に対応しています。",
  ),
  "{0} 内没有找到模组清单 manifest.json。": (
    "No manifest.json in {0}.",
    "{0} に manifest.json がありません。",
  ),
  "已有相同包 ID，请在方块仓中选择更新或覆盖安装。": (
    "Pack already present. Choose update or overwrite.",
    "同じ ID があります。更新または上書きを選んでください。",
  ),
  "未找到基岩版的商店目录，请检查当前游戏目录。": (
    "Store folder missing. Check the game folder.",
    "ストアフォルダーがありません。設定を確認してください。",
  ),
  "缺少包标识或安装文件。": ("Missing pack IDs or files.", "パック ID またはファイルがありません。"),
  "安装文件中有重复的包 ID，请只选择一个版本。": (
    "Duplicate pack IDs. Select one version.",
    "ID が重複しています。1 バージョンのみ選んでください。",
  ),
  "所选文件与要更新的模组不一致。请一次选择完整的配套包。": (
    "Files don’t match the mod. Select a complete set.",
    "対象と異なります。対応パック一式を選択してください。",
  ),
  "文件与库中记录的包 ID 不完全匹配，已取消整套安装。": (
    "Pack IDs do not match the library. Install cancelled.",
    "ライブラリの ID と一致しないため中止しました。",
  ),
  "原模组已移走，请刷新后重试。": (
    "Original mod moved. Refresh and retry.",
    "元のファイルが移動しました。再読み込みしてください。",
  ),
  "方块仓": ("BlockDock", "BlockDock"),
  "正在读取游戏目录": ("Reading game folder", "ゲームフォルダーを読み込み中"),
  "世界文件已变更。请先将当前调整保存为预设，再刷新。": (
    "World changed. Save edits as a preset before refreshing.",
    "ワールドが変わりました。変更をプリセットに保存してから更新してください。",
  ),
  "操作未完成": ("Couldn’t complete action", "操作を完了できません"),
  "读取失败": ("Read failed", "読み込み失敗"),
  "打开配置目录": ("Open settings folder", "設定フォルダーを開く"),
  "重新读取": ("Retry", "再読み込み"),
  "取消下载": ("Cancel", "中止"),
  "世界模板": ("World template", "ワールドテンプレート"),
  "未命名商品": ("Untitled", "名前なし"),
  "商品 {0}": ("Item {0}", "商品 {0}"),
  "附加包": ("Add-on", "アドオン"),
  "资源包": ("Resources", "リソース"),
  "混搭包": ("Mash-up", "マッシュアップ"),
  "皮肤包": ("Skin pack", "スキンパック"),
  "装扮": ("Cosmetic", "衣装"),
  "其他内容": ("Other", "その他"),
  "商城已装": ("Store install", "ストア版"),
  "外部已装": ("External install", "外部版"),
  "部分同 ID": ("ID overlap", "一部 ID 重複"),
  "部分下载": ("Partial", "一部のみ"),
  "可恢复": ("Restorable", "復元可"),
  "本机未找到": ("Not found", "未検出"),
  "待核对": ("Check needed", "要確認"),
  "有新版本": ("New version", "新版あり"),
  "版本相同": ("Same version", "同じバージョン"),
  "商城版本较低": ("Older in store", "ストア版が古い"),
  "版本有升有降": ("Mixed versions", "バージョン混在"),
  "版本待核对": ("Check version", "要確認"),
  "模组": ("Mods", "アドオン"),
  "其它": ("Other", "その他"),
  "未下载": ("Not downloaded", "未ダウンロード"),
  "可更新": ("Updates", "更新"),
  "礼包": ("Bundle", "バンドル"),
  "上次同步": ("Last sync", "前回"),
  "商城": ("Store", "ストア"),
  "本机 v{0}  →  {1} v{2}": ("Local v{0}  →  {1} v{2}", "現在 v{0}  →  {1} v{2}"),
  "请先在线同步库，确认该商品可用。": (
    "Sync your library online to verify this item.",
    "オンラインで同期して商品を確認してください。",
  ),
  "需要重新验证微软账户": ("Verify Microsoft account again", "Microsoft アカウントの再認証が必要です"),
  "本机登录记录不可用": ("Saved sign-in unavailable", "ログイン情報が使えません"),
  "自动续期暂未完成": ("Renewal pending", "自動更新未完了"),
  "Xbox 用户验证失败": ("Xbox verification failed", "Xbox 認証失敗"),
  "Xbox 商城授权失败（XSTS）": (
    "Xbox store access failed (XSTS)",
    "Xbox ストア認証失敗（XSTS）",
  ),
  "基岩版服务地址验证失败": ("Bedrock address check failed", "統合版サービスの確認失敗"),
  "PlayFab 登录失败": ("PlayFab sign-in failed", "PlayFab ログイン失敗"),
  "基岩版会话建立失败": ("Bedrock session failed", "統合版への接続失敗"),
  "读取库失败": ("Can’t read library", "ライブラリ読み込み失敗"),
  "库尚未同步": ("Library not synced", "ライブラリ未同期"),
  "请登录 Xbox 官网查看账号限制和申诉方式。": (
    "Check account restrictions and appeals on Xbox.com.",
    "Xbox 公式サイトで制限と異議申し立て方法を確認してください。",
  ),
  "请让家庭组织者检查 Xbox 家长控制设置。": (
    "Ask your family organizer to check Xbox parental controls.",
    "ファミリー管理者に Xbox 保護者設定の確認を依頼してください。",
  ),
  "请用同一微软账号登录 Xbox 官网，按提示创建玩家档案。": (
    "Sign in to Xbox with the same Microsoft account and create a profile.",
    "同じ Microsoft アカウントで Xbox にログインし、プロフィールを作成してください。",
  ),
  "请登录 Xbox 官网查看并接受最新服务条款。": (
    "Review the latest terms on Xbox.com.",
    "Xbox サイトで最新の利用規約を確認してください。",
  ),
  "Xbox 提示当前国家或地区无法使用此服务，请联系 Xbox 支持。": (
    "Xbox reports this region is unsupported. Contact Xbox Support.",
    "非対応地域です。Xbox サポートにお問い合わせください。",
  ),
  "请登录 Xbox 官网按提示完成年龄验证。": (
    "Complete age verification on Xbox.com.",
    "Xbox サイトで年齢確認を完了してください。",
  ),
  "请检查家庭组设置的可用时段。": (
    "Check allowed hours in family settings.",
    "ファミリー設定で利用時間を確認してください。",
  ),
  "该账号需要加入微软家庭组，请联系家庭组织者。": (
    "Contact your organizer to join a Microsoft family.",
    "管理者に Microsoft ファミリーへの追加を依頼してください。",
  ),
  "请在 Xbox 官网完成账号维护提示。": (
    "Complete account maintenance on Xbox.com.",
    "Xbox サイトでアカウントの手続きを完了してください。",
  ),
  "请重新授权微软账户以继续同步。": (
    "Authorize Microsoft again to continue syncing.",
    "同期を続けるには Microsoft で再認証してください。",
  ),
  "无法载入已保存的账户，请检查本机数据目录。": (
    "Can’t load account. Check the app data folder.",
    "アカウントを読み込めません。アプリデータを確認してください。",
  ),
  "未能读取账户服务的返回结果，请重试。": (
    "Couldn’t read the service response. Retry.",
    "応答を読み取れません。再試行してください。",
  ),
  "未确认本机登录记录已清除，请重试。": (
    "Couldn’t confirm removal of saved sign-in. Retry.",
    "ログイン情報の削除を確認できません。再試行してください。",
  ),
  "行为包": ("Behavior", "ビヘイビアー"),
  "外部": ("External", "外部"),
  "市场": ("Marketplace", "マーケット"),
  "共享": ("Shared", "共有"),
  "开发": ("Dev", "開発"),
  "世界内": ("In world", "ワールド内"),
  "商店": ("Store", "ストア"),
  "模板": ("Template", "テンプレート"),
  "未找到": ("Missing", "不足"),
  "外部  开发": ("External  Dev", "外部  開発"),
  "无效的包 UUID：{0}": ("Invalid pack UUID  {0}", "無効なパック UUID  {0}"),
  "包版本格式有误：{0}": ("Invalid pack version  {0}", "無効なバージョン  {0}"),
  "{0}配置不是列表，已停止读取": ("{0} settings must be a list", "{0} 設定が一覧ではありません"),
  "{0}有重复引用：{1}，已停止读取": ("Duplicate {0} reference  {1}", "{0} 参照の重複  {1}"),
  "该附件是皮肤包，请在基岩版中管理皮肤。": (
    "Manage skin packs in Minecraft.",
    "スキンパックはゲーム内で管理してください。",
  ),
  "该附件是世界模板，无法作为独立模组安装。": (
    "World templates can’t be installed as standalone mods.",
    "ワールドテンプレートはアドオンとして導入できません。",
  ),
  "清单未标明独立的行为包或资源包，已停止安装。": (
    "No standalone behavior or resource pack in manifest.",
    "単独パックがマニフェストにありません。",
  ),
  "模组类型与所在目录不一致": ("Pack type and folder differ", "パック種類とフォルダーが異なります"),
  "未知包  {0}": ("Unknown  {0}", "不明  {0}"),
  "模组依赖了同一个包的不同版本。": ("Conflicting dependency versions.", "依存バージョンが競合しています。"),
  "{0} 只能在游戏的全局资源中启用。": (
    "Enable {0} in Global Resources only.",
    "{0} はグローバルリソース専用です。",
  ),
  "请先安装 {0}。": ("Install {0} first.", "先に {0} を導入してください。"),
  "缺少 {0} 的依赖包\n{1}  v{2}\n请先安装匹配的版本。": (
    "Missing dependency for {0}\n{1}  v{2}\nInstall this version first.",
    "{0} の依存不足\n{1}  v{2}\n先に導入してください。",
  ),
  "{0}  v{1}  缺少文件": ("{0}  v{1}  Missing files", "{0}  v{1}  ファイル不足"),
  "{0}  缺少依赖 {1}  v{2}": ("{0}  Requires {1}  v{2}", "{0}  依存不足 {1}  v{2}"),
  "文件过大：{0}": ("File too large  {0}", "ファイルが大きすぎます  {0}"),
  "农业与食物": ("Farming & food", "農業・食料"),
  "建筑与家具": ("Building & furniture", "建築・家具"),
  "工具与装备": ("Tools & gear", "道具・装備"),
  "交通与机械": ("Transport & machines", "乗り物・機械"),
  "界面与辅助": ("Interface & utilities", "UI・補助"),
  "材质与光影": ("Textures & shaders", "テクスチャ・光源"),
  "冒险与生存": ("Adventure & survival", "冒険・サバイバル"),
  "其他": ("Other", "その他"),
  "双包": ("Paired", "セット"),
  "同一模组需要不同版本，请分别检查依赖。": (
    "Conflicting versions. Check dependencies.",
    "必要なバージョンが異なります。依存関係を確認してください。",
  ),
  "可从本机恢复": ("Restore locally", "復元可能"),
  "请先从回收站恢复整套文件。": (
    "Restore the full set from Trash first.",
    "先にごみ箱から一式を復元してください。",
  ),
  "正在同步": ("Syncing", "同期中"),
  "请等待本次同步完成。": ("Wait for sync to finish.", "同期完了までお待ちください。"),
  "当前为缓存": ("Cached list", "キャッシュ"),
  "请先在线同步库。缓存不保存临时下载链接。": (
    "Sync online first. Temporary links are never cached.",
    "先にオンライン同期してください。一時リンクは保存されません。",
  ),
  "缺少独立商品资料": ("No individual listing", "個別情報なし"),
  "只有礼包记录，暂时无法核对模组版本或单独下载。": (
    "Only bundle details are available. Cannot check versions or download separately.",
    "バンドル情報のみのため、個別の更新確認と取得はできません。",
  ),
  "本机模板": ("Local template", "取得済み"),
  "已找到本机模板。可在基岩版创建世界时选用，更新请在游戏内完成。": (
    "Select this template when creating a world. Update in Minecraft.",
    "ワールド作成時に選択できます。更新はゲーム内で行ってください。",
  ),
  "模板待核对": ("Check template", "要確認"),
  "需要一份独立模板及完整的模板 ID 和版本。": (
    "A standalone template with ID and version is required.",
    "ID とバージョンのある単独テンプレートが必要です。",
  ),
  "游戏内内容": ("In-game item", "ゲーム内商品"),
  "此类内容请在基岩版中查看。": ("View in Minecraft.", "ゲーム内で確認してください。"),
  "包 ID 不完整": ("Incomplete IDs", "ID 不足"),
  "商品没有完整的包标识，无法核对下载内容。": (
    "Missing pack IDs prevent download verification.",
    "パック ID が不足し検証できません。",
  ),
  "商城目录不可用": ("Store folder unavailable", "ストアフォルダーなし"),
  "未找到基岩版商城目录，请检查当前游戏目录。": (
    "Check the selected game folder for store files.",
    "ゲームフォルダーでストアの場所を確認してください。",
  ),
  "本机扫描异常": ("Scan failed", "読み取りエラー"),
  "本机有清单未能读取，请先检查读取提示。": (
    "Can’t read some manifests. Check scan warnings.",
    "読めないマニフェストがあります。警告を確認してください。",
  ),
  "文件受保护": ("Protected files", "保護ファイル"),
  "涉及开发目录或受保护的文件，请在对应的来源中检查更新。": (
    "Check the original source for updates to development or protected files.",
    "開発用・保護ファイルは配布元で更新を確認してください。",
  ),
  "需重新核对": ("Recheck", "再確認"),
  "暂时无法核对本机文件或库中记录，请重新同步。": (
    "Can’t verify local files or library. Sync again.",
    "ファイルまたはライブラリを確認できません。再同期してください。",
  ),
  "正在核对文件链接": ("Checking link", "リンクを確認中"),
  "正在向商城确认文件是否可用，不会下载模组。": (
    "Checking availability without downloading files.",
    "ファイルを取得せずに確認しています。",
  ),
  "方块仓直装暂不可用  HTTP {0}": (
    "Direct install unavailable  HTTP {0}",
    "直接取得不可  HTTP {0}",
  ),
  "可直接安装。": ("Direct install available.", "直接インストールできます。"),
  "本机已有相同 ID 的外部包。可点「本机详情」查看文件及版本。请勿直接删除正在使用的文件。": (
    "External packs share these IDs. Check Local details. Avoid removing files in use.",
    "外部版に同じ ID があります。詳細を確認し、使用中のファイルは削除しないでください。",
  ),
  "可以先用默认浏览器查看商品。只有选择下方的游戏入口才会启动基岩版，仍需在游戏内点击「下载」。": (
    "View the listing in your browser or open Minecraft and select Download there.",
    "ブラウザーで確認できます。ゲーム内で開いた場合は「ダウンロード」を選択してください。",
  ),
  "在浏览器中查看商城": ("View Marketplace in browser", "ブラウザーでストアを開く"),
  "在浏览器中查看商品": ("View in browser", "ブラウザーで商品を見る"),
  "在游戏中打开已拥有": ("Open owned items in game", "ゲームで所有商品を開く"),
  "在游戏中打开商品": ("Open item in game", "ゲームで商品を開く"),
  "在游戏中下载完成后，请回到方块仓点击「刷新」。": (
    "After downloading in the game, return to BlockDock and click Refresh.",
    "ゲームでダウンロードしたら、BlockDock に戻り「再読み込み」を押してください。",
  ),
  "重试直装": ("Retry install", "再試行"),
  "请重新核对": ("Check again", "再確認"),
  "商城资料已变化，请重新打开商品。": (
    "Listing changed. Reopen the item.",
    "商品情報が変わりました。開き直してください。",
  ),
  "商城未打开": ("Store unavailable", "ストアを開けません"),
  "请检查游戏和默认浏览器的安装。": (
    "Check Minecraft and your default browser.",
    "ゲームと既定のブラウザーを確認してください。",
  ),
  "确认安装世界模板": ("Install world template", "テンプレート導入"),
  "确认安装": ("Confirm install", "インストールの確認"),
  "确认降级并覆盖": ("Confirm downgrade and overwrite", "ダウングレードの確認"),
  "确认补齐配套包": ("Complete pack set", "不足パックの追加"),
  "确认更新": ("Confirm update", "更新を確認"),
  "确认覆盖安装": ("Confirm overwrite", "上書きを確認"),
  "从缓存降级并覆盖": ("Downgrade from cache", "キャッシュで旧版に戻す"),
  "确认从缓存更新": ("Update from cache", "キャッシュから更新"),
  "确认从缓存覆盖": ("Replace from cache", "キャッシュから上書き"),
  "确认从缓存安装": ("Install from cache", "キャッシュから導入"),
  "确认下载并安装": ("Download and install", "ダウンロードして導入"),
  "下载并降级覆盖": ("Download and downgrade", "ダウンロードして旧版に戻す"),
  "确认下载并补齐": ("Download missing packs", "不足パックを取得"),
  "确认下载并更新": ("Download and update", "ダウンロードして更新"),
  "确认下载并覆盖": ("Download and replace", "ダウンロードして上書き"),
  "可复用缓存 {0}  {1} 个文件": ("Cached {0}  Files {1}", "再利用 {0}  {1} ファイル"),
  "本次下载 0 B，确认后直接校验并安装缓存文件。": (
    "Download 0 B. Verify and install from cache after confirmation.",
    "ダウンロード 0 B。確認後にキャッシュを検証し導入します。",
  ),
  "查询中…": ("Checking…", "確認中…"),
  "预计下载 {0}  {1} 个文件": (
    "Download {0}  Files {1}",
    "ダウンロード {0}  {1} ファイル",
  ),
  "尚未下载模板。确认后校验并自动安装。": (
    "Confirm to download, verify and install the template.",
    "確認後にテンプレートを取得・検証・導入します。",
  ),
  "尚未下载模组。确认后只下载缺少的文件，校验通过后自动安装。": (
    "After confirmation only missing files download, then verification and installation run automatically.",
    "確認後に不足分のみ取得し、検証と導入を自動で行います。",
  ),
  "只安装模组，附带的皮肤包由游戏管理。": (
    "Skins are handled separately in Minecraft.",
    "付属スキンはゲームが管理します。",
  ),
  "世界模板 v{0}  仅写入商城模板目录，不会修改已有存档。游戏仍会核验使用权。": (
    "Template v{0} goes in the store folder only. Existing worlds are unchanged. Minecraft verifies access.",
    "テンプレート v{0} をストアにのみ導入します。既存ワールドは変更せず、利用権はゲームが確認します。",
  ),
  "同 ID 的外部包将移入回收站，改用商城文件。": (
    "External packs with matching IDs move to Trash and are replaced by store files.",
    "同じ ID の外部パックをごみ箱に移しストア版に置き換えます。",
  ),
  "部分商城版本低于本机，确认后会降级。": ("Some packs will be downgraded.", "一部のパックは旧版になります。"),
  "商城未提供完整版本。允许同版覆盖或升级，如果发现降级会自动停止。": (
    "Version data incomplete. Upgrades and matching versions are allowed. Downgrades stop automatically.",
    "版情報が不完全です。同版と更新のみ許可し、旧版なら停止します。",
  ),
  "版本相同，只有需要修复或重新安装时才需要下载。": (
    "Same version. Download only for repair or reinstall.",
    "同じ版です。修復や再インストール時のみ取得してください。",
  ),
  "使用中的世界  {0}": ("Used in  {0}", "使用中  {0}"),
  "旧文件移至回收站。需要更新世界引用时会先备份，保留载入顺序和兼容的子包设置。": (
    "Old files move to Trash. World references are backed up before updates. Order and compatible subpacks are kept.",
    "旧版はごみ箱に移動します。参照更新前にバックアップし、順序と互換サブパックを保持します。",
  ),
  "安装后不会自动启用，也不会修改世界。": (
    "No auto-enable or world changes.",
    "自動有効化やワールドの変更は行いません。",
  ),
  "重新下载": ("Download again", "再取得"),
  "忽略本次缓存，重新核对下载量后再确认": (
    "Ignore cache and review download size again",
    "キャッシュを使わず容量を再確認",
  ),
  "新增": ("New", "新規"),
  "可升级": ("Upgrade", "更新可"),
  "将降级": ("Downgrade", "旧版へ"),
  "本机版本": ("Local", "現在の版"),
  "未安装": ("Not installed", "未導入"),
  "模组包  {0}": ("Pack  {0}", "パック  {0}"),
  "商城版本": ("Store version", "ストア版"),
  "账号、游戏目录或商城资料已变更，请重新查看后再操作。": (
    "Account, game folder or listing changed. Check again.",
    "アカウント、フォルダーまたは商品情報が変わりました。再確認してください。",
  ),
  "正在核对安装条件": ("Checking requirements", "導入条件を確認中"),
  "商城与本机的包类型不一致，请先核对文件。": (
    "Pack types differ. Check local files.",
    "パックの種類が異なります。確認してください。",
  ),
  "本机包标识与商城不一致，请刷新本机记录。": (
    "Pack ID mismatch. Refresh local files.",
    "パック ID が一致しません。再確認してください。",
  ),
  "正在核对下载缓存": ("Checking cache", "キャッシュを確認中"),
  "正在核对下载目标": ("Checking destination", "保存先を確認中"),
  "未开始下载": ("Download not started", "ダウンロード未開始"),
  "本次文件总量超过 1 GB 上限，请在游戏中安装。": (
    "Over 1 GB. Install in Minecraft.",
    "1 GB を超えています。ゲーム内で導入してください。",
  ),
  "正在读取已验证的缓存": ("Reading verified cache", "キャッシュを読み込み中"),
  "正在准备下载": ("Preparing download", "ダウンロードを準備中"),
  "下载 {0} / {1}  {2}{3}": (
    "Download {0} / {1}  {2}{3}",
    "ダウンロード {0} / {1}  {2}{3}",
  ),
  "正在校验包 ID、版本和配套文件": (
    "Verifying pack IDs, versions and files",
    "ID、バージョン、ファイルを確認中",
  ),
  "安装未完成": ("Install incomplete", "インストール未完了"),
  "下载未完成": ("Download incomplete", "ダウンロード未完了"),
  "文件已缓存。重试时会先核对文件。需要从商城重新获取时，可在确认窗口选择「重新下载」。": (
    "Files cached. Retry verifies them first. Choose Download again to get new copies.",
    "ファイルを保存しました。再試行時に検証します。新たに取得する場合は「再取得」を選んでください。",
  ),
  "已缓存 {0} 个文件，重试时只下载缺少的部分。": (
    "Cached {0} files. Retry downloads only missing files.",
    "{0} ファイルを保存済み。再試行では不足分のみ取得します。",
  ),
  "重试安装": ("Retry install", "導入を再試行"),
  "重试下载": ("Retry download", "取得を再試行"),
  "文件已写入，但未确认全部包，请刷新本机记录。": (
    "Files saved but some packs were not detected. Refresh local files.",
    "保存済みですが一部未検出です。再確認してください。",
  ),
  "已更新": ("Updated", "更新済み"),
  "已安装": ("Installed", "導入済み"),
  "部分本机包无法读取，请先核对扫描提示。": (
    "Some local packs are unreadable. Check scan warnings.",
    "読めないパックがあります。警告を確認してください。",
  ),
  "「{0}」与配套包的版本不匹配。": (
    "“{0}” and its partner use different versions.",
    "「{0}」と対応パックの版が異なります。",
  ),
  "新版没有声明原来的双包配对关系，已停止替换。": (
    "Version no longer declares the original pairing. Replacement stopped.",
    "元の組み合わせが宣言されていないため置換を中止しました。",
  ),
  "「{0}」使用的子包在新版中不存在，请先更改子包设置。": (
    "Change the subpack in “{0}” first. It’s missing in the new version.",
    "「{0}」のサブパックが新版にありません。先に変更してください。",
  ),
  "「{0}」更新后会缺少依赖，已停止替换。\n{1}": (
    "Missing dependencies after updating “{0}”. Replacement stopped.\n{1}",
    "「{0}」の更新後に依存不足となるため中止しました。\n{1}",
  ),
  "已有同 ID 文件，请确认更新或覆盖安装。": (
    "ID already installed. Confirm update or replacement.",
    "同じ ID があります。更新か上書きを確認してください。",
  ),
  "没有可更新的更高版本。": ("No newer version.", "新版はありません。"),
  "待安装文件已变化，请重新选择。": (
    "Files changed. Select them again.",
    "ファイルが変わりました。再選択してください。",
  ),
  "世界或模组文件已更改，请重新检查后确认。": (
    "World or mod changed. Review again.",
    "ワールドまたはファイルが変わりました。再確認してください。",
  ),
  "备份目录冲突，请重试。": (
    "Backup folder conflict. Retry.",
    "バックアップ先が競合しています。再試行してください。",
  ),
  "目标位置已变化，请重新检查。": (
    "Destination changed. Check again.",
    "保存先が変わりました。再確認してください。",
  ),
  "写入后核对包 ID 和版本失败。": (
    "Pack ID or version check failed after writing.",
    "保存後の ID または版の検証に失敗しました。",
  ),
  "原位置被占用。": ("Original location is occupied.", "元の場所は使用中です。"),
  "替换失败，部分文件无法自动恢复。请检查「备份与回收站」。\n{0}\n{1}": (
    "Replacement failed. Some files need manual recovery from Backups & Trash.\n{0}\n{1}",
    "置換に失敗しました。一部のファイルは「バックアップ」から復元してください。\n{0}\n{1}",
  ),
  "无效的安装临时目录。": ("Invalid staging folder.", "一時フォルダーが無効です。"),
  "下一步确认更新": ("Review update", "更新内容を確認"),
  "至少一个包有新版本且没有降级时才可更新": (
    "Requires a newer pack and no downgrades",
    "新しいパックがあり、旧版に戻らない場合のみ更新可",
  ),
  "覆盖安装": ("Overwrite", "上書き"),
  "确认更新模组？": ("Update mod?", "更新しますか？"),
  "确认降级并覆盖？": ("Downgrade and overwrite?", "旧版で上書きしますか？"),
  "确认覆盖安装？": ("Overwrite files?", "上書きしますか？"),
  "以下版本号来自包内的 manifest.json。商品名称中的数字可能不同。": (
    "Versions come from manifest.json and may differ from the item title.",
    "表示は manifest.json のバージョンです。商品名の数字と異なる場合があります。",
  ),
  "将把同 ID 的外部包移入回收站，改用本次下载的商城文件。使用权由游戏核验。": (
    "Move matching external packs to Trash and install store files. Minecraft verifies access.",
    "同じ ID の外部版をごみ箱に移しストア版を導入します。利用権はゲームが確認します。",
  ),
  "有包比本机版本旧，覆盖安装会降级。": (
    "Overwriting will downgrade some packs.",
    "上書きで一部のパックが旧版になります。",
  ),
  "已是相同版本。覆盖安装会重新写入整套文件。": (
    "Same version. Overwriting replaces the entire set.",
    "同じ版です。上書きで一式を置き換えます。",
  ),
  "没有世界启用这套旧包。": ("No worlds use the old packs.", "旧版を使用中のワールドはありません。"),
  "确认后会将旧包移入回收站。版本变化时，会备份并更新相关世界的包引用，保留载入顺序和子包设置。已存预设保留原版本。": (
    "Old packs move to Trash. Version changes back up and update world references, preserving order and subpacks. Presets keep original versions.",
    "旧版はごみ箱に移動します。版変更時は参照をバックアップして更新し、順序とサブパックを維持します。プリセットは元の版のままです。",
  ),
  "选择操作后还需确认一次。取消会清理临时文件，保留原包。": (
    "Confirm once more after choosing. Cancel to clear temporary files and keep originals.",
    "選択後にもう一度確認します。キャンセル時は一時ファイルを消去し元のファイルを保持します。",
  ),
  "当前版本": ("Current", "現在"),
  "新版本": ("New version", "新版"),
  "有回收站记录无法读取。{0}": ("Unreadable Trash record. {0}", "ごみ箱の読み取り失敗。{0}"),
  "「{0}」有{1}清单无法读取": (
    "Unreadable {1} manifest in “{0}”",
    "「{0}」の{1}マニフェストを読めません",
  ),
  "无法检查「{0}」的{1}": ("Can’t check {1} in “{0}”", "「{0}」の{1}を確認できません"),
  "「{0}」存在无效的{1}历史条目": ("Invalid {1} history in “{0}”", "「{0}」の{1}履歴が無効です"),
  "「{0}」的{1}历史不可读": ("Unreadable {1} history in “{0}”", "「{0}」の{1}履歴を読めません"),
  "不支持链接目录或文件：{0}": ("Links unsupported  {0}", "リンクは未対応です  {0}"),
  "目录不在指定范围内。": ("Folder outside allowed location.", "対象範囲外です。"),
  "请先保存并退出基岩版游戏或服务端，再修改游戏文件。当前的调整会保留。": (
    "Save and exit Bedrock or the server before editing files. Your changes will be kept.",
    "ファイルの編集前にゲームまたはサーバーを保存して終了してください。変更内容は保持されます。",
  ),
  "模板缺少世界模块或 level.dat，未安装。": (
    "Missing world module or level.dat. Template not installed.",
    "ワールドモジュールまたは level.dat がないため、テンプレートをインストールできません。",
  ),
  "本机有世界模板无法读取，已停止安装以免重复。": (
    "A local template is unreadable. Installation stopped to prevent duplicates.",
    "読み取れないテンプレートがあるため、重複を避けてインストールを中止しました。",
  ),
  "预览版": ("Preview", "プレビュー"),
  "正式版": ("Release", "通常版"),
  "请选择包含 minecraftWorlds 或模组文件夹的 com.mojang 目录。": (
    "Choose a com.mojang folder containing minecraftWorlds or pack folders.",
    "minecraftWorlds またはパックを含む com.mojang フォルダーを選択してください。",
  ),
  "请选数字账号下的 com.mojang，程序会自动关联 Shared。": (
    "Choose com.mojang under the numeric account ID. Shared will be linked automatically.",
    "数字のアカウント ID 内の com.mojang を選んでください。Shared は自動で関連付けられます。",
  ),
  "自定义账号": ("Custom account", "指定アカウント"),
  "自定义": ("Custom", "カスタム"),
  "全局资源": ("Global resources", "グローバルリソース"),
  "无法读取{0}历史名称": ("Cannot read previous names for {0}", "{0} の以前の名前を読み取れません"),
  "无法读取世界模板的包清单": (
    "Cannot read the world template manifest",
    "ワールドテンプレートのマニフェストを読み取れません",
  ),
  "缺少 level.dat": ("Missing level.dat", "level.dat がありません"),
  "配置文件过大": ("Configuration file too large", "設定ファイルが大きすぎます"),
  "无法读取世界配置，已保护原文件。\n{0}": (
    "Cannot read the world settings. Original file preserved.\n{0}",
    "ワールド設定を読み取れません。元のファイルを保護しました。\n{0}",
  ),
  "当前世界路径已更改。": ("The current world path has changed.", "現在のワールドのパスが変わりました。"),
  "世界已移走，请刷新。": ("World moved. Please refresh.", "ワールドが移動されました。再読み込みしてください。"),
  "游戏文件已在外部被修改。请先保存为预设，再刷新。": (
    "Game files changed externally. Save a preset before refreshing.",
    "ゲームファイルが外部で変更されました。プリセットを保存してから再読み込みしてください。",
  ),
  "写入后校验失败。": ("Verification failed after writing.", "書き込み後の検証に失敗しました。"),
  "原世界已移走，无法操作世界内的文件。": (
    "World moved. Its files cannot be modified.",
    "元のワールドが移動され、ファイルを操作できません。",
  ),
  "只能移除共享包和本机商店下载文件。": (
    "Only shared packs and local Marketplace downloads can be removed.",
    "共有パックとダウンロード済みのマーケットプレイス商品だけを削除できます。",
  ),
  "回收站目录名无效。": ("Invalid trash folder name.", "ごみ箱のフォルダー名が無効です。"),
  "目标已存在，已取消以免覆盖。": (
    "Destination exists. Cancelled to prevent overwriting.",
    "保存先が存在するため上書きを中止しました。",
  ),
  "无法卸载该来源的模组。": (
    "Cannot uninstall mods from this source.",
    "この入手元の Mod はアンインストールできません。",
  ),
  "模组目录不匹配，请刷新。": (
    "Mod folder mismatch. Please refresh.",
    "Mod フォルダーが一致しません。再読み込みしてください。",
  ),
  "无法核对「{0}」的配置，请先检查存档。": (
    "Cannot verify settings for “{0}”. Check the world save.",
    "「{0}」の設定を確認できません。セーブデータを確認してください。",
  ),
  "「{0}」启用的是 {1}，将保留该版本的启用记录。": (
    "“{0}” uses {1}. This version will stay enabled.",
    "「{0}」では {1} を使用中です。このバージョンは有効のままにします。",
  ),
  "（同时停用依赖它的 {0}，保留文件）": (
    " (also disables {0}, which depends on it, keeping its files)",
    "（依存する {0} も無効にし、ファイルは残します）",
  ),
  "世界启用情况已变化，请刷新后重新确认。": (
    "Enabled mods changed. Refresh and confirm again.",
    "有効な Mod が変更されました。再読み込みしてから再確認してください。",
  ),
  "世界内模组来源无效。": ("Invalid source for a world mod.", "ワールド内の Mod の入手元が無効です。"),
  "回收站清单与文件不一致。": (
    "Trash manifest does not match files.",
    "ごみ箱の記録とファイルが一致しません。",
  ),
  "有一套回收站文件不完整，已跳过。": (
    "Skipped an incomplete set of files in trash.",
    "ごみ箱の不完全なファイル一式をスキップしました。",
  ),
  "已跳过无法读取的回收站记录。{0}": (
    "Skipped unreadable trash records. {0}",
    "読み取れないごみ箱の記録をスキップしました。{0}",
  ),
  "此模组由世界模板或开发目录管理，不能直接删除。": (
    "This mod is managed by a world template or development folder and cannot be deleted here.",
    "この Mod はテンプレートまたは開発フォルダーで管理されているため、直接削除できません。",
  ),
  "缺少世界配置。": ("World settings missing.", "ワールド設定がありません。"),
  "模组位置不匹配。": ("Mod location mismatch.", "Mod の場所が一致しません。"),
  "模组文件已更改，请刷新。": (
    "Mod files changed. Please refresh.",
    "Mod ファイルが変更されました。再読み込みしてください。",
  ),
  "仍在使用该模组。": ("This mod is still in use.", "この Mod は使用中です。"),
  "下列世界或全局资源仍在使用此模组：{0}。\n请先在相应位置停用并应用。": (
    "Still used by these worlds or global resources: {0}.\nDisable it there and apply your changes first.",
    "次のワールドまたはグローバルリソースで使用中です。{0}\n先に対象の場所で無効にして適用してください。",
  ),
  "模组目录冲突。": ("Mod folder conflict.", "Mod フォルダーが競合しています。"),
  "部分世界未能回滚，请从配置备份恢复。": (
    "Could not revert some worlds. Restore their settings from backup.",
    "一部のワールドを元に戻せません。設定バックアップから復元してください。",
  ),
  "无效的回收站记录。": ("Invalid trash record.", "ごみ箱の記録が無効です。"),
  "回收站记录已变化。": ("Trash record changed.", "ごみ箱の記録が変更されました。"),
  "存在其他文件或链接，未执行永久清理。": (
    "Other files or links found. Permanent deletion cancelled.",
    "別のファイルまたはリンクがあるため、完全削除を中止しました。",
  ),
  "回收站内容已变化，请刷新。": (
    "Trash contents changed. Please refresh.",
    "ごみ箱の内容が変わりました。再読み込みしてください。",
  ),
  "回收站内容已变化，请重新打开。": (
    "Trash contents changed. Please reopen.",
    "ごみ箱の内容が変わりました。開き直してください。",
  ),
  "已存在相同 UUID 的包，未覆盖。": (
    "Pack with the same UUID already exists. Original kept.",
    "同じ UUID のパックが存在するため上書きしませんでした。",
  ),
  "基岩版模组管理器": ("Bedrock Mod Manager", "統合版 Mod 管理"),
  "世界列表": ("Worlds", "ワールド"),
  "刷新世界列表": ("Refresh world list", "ワールド一覧を更新"),
  "世界列表已刷新": ("World list refreshed", "ワールド一覧を更新しました"),
  "离线新建世界": ("Create a world offline", "オフラインで作成"),
  "未检测到游戏目录": ("Game folder not found", "ゲームフォルダー未検出"),
  "还没有本地存档": ("No local worlds yet", "ローカルワールドなし"),
  "保存当前启用列表和顺序": ("Save active mods and load order", "有効な Mod と順序を保存"),
  "查看预设「{0}」": ("View “{0}”", "「{0}」を表示"),
  "预设详情 {0}": ("Preset details {0}", "プリセット詳細 {0}"),
  "匹配模板 {0}": ("Matching template {0}", "対応テンプレート {0}"),
  "配置 {0}": ("Configuration {0}", "設定 {0}"),
  "预设中没有{0}。": ("No {0} in this preset.", "このプリセットに{0}はありません。"),
  "载入预设": ("Load preset", "プリセットを読み込む"),
  "用当前配置覆盖": ("Replace with current setup", "現在の設定で上書き"),
  "预设操作": ("Preset options", "プリセット操作"),
  "还没有预设": ("No presets yet", "プリセットなし"),
  "保存后可跨世界复用": ("Reuse a setup across worlds", "他のワールドでも使えます"),
  "保存当前配置": ("Save current setup", "現在の設定を保存"),
  "游戏运行中": ("Game running", "起動中"),
  "{0} 个包  {1}/{2}": ("{0} packs  {1}/{2}", "{0} パック  {1}/{2}"),
  "配置异常": ("Invalid settings", "設定エラー"),
  "开始管理模组": ("Manage your mods", "Mod 管理を開始"),
  "选择游戏目录以连接基岩版": ("Choose your Bedrock game folder", "統合版のゲームフォルダーを選択"),
  "新建或载入一个本地世界": ("Create or load a local world", "ワールドを作成または読み込み"),
  "配置读取异常  查看原因": ("Settings error  Details", "設定エラー  詳細"),
  "{0} 行为包": ("{0} behavior", "行動 {0}"),
  "{0} 资源包": ("{0} resource", "リソース {0}"),
  "打开世界文件夹": ("Open world folder", "ワールドフォルダーを開く"),
  "完整备份为 .mcworld": ("Back up as .mcworld", ".mcworld でバックアップ"),
  "已隐藏": ("Hidden", "非表示"),
  "模组库": ("Mod library", "Mod ライブラリ"),
  "扫描提示": ("Scan notes", "スキャン通知"),
  "安装模组": ("Install mods", "Mod を導入"),
  "多选文件或拖入窗口，配套文件一次安装": (
    "Select files or drop them here to install packs together",
    "複数選択またはドロップで関連パックを一括導入",
  ),
  "安装模组文件": ("Install files", "ファイルから導入"),
  "安装文件夹": ("Install folder", "フォルダーから導入"),
  "打开共享目录": ("Open shared folder", "共有フォルダーを開く"),
  "更多安装方式": ("More install options", "その他の導入方法"),
  "搜索模组": ("Search mods", "Mod を検索"),
  "按分类筛选": ("Filter by category", "カテゴリで絞り込む"),
  "全部分类": ("All categories", "全カテゴリ"),
  "分类": ("Category", "カテゴリ"),
  "恢复默认排序": ("Default order", "標準の並び順"),
  "按占用空间从大到小": ("Largest first", "サイズの大きい順"),
  "已启用": ("Enabled", "有効"),
  "返回": ("Back", "戻る"),
  "已隐藏 {0}": ("Hidden {0}", "非表示 {0}"),
  "查看已隐藏的模组": ("Show hidden mods", "非表示の Mod を表示"),
  "按商城目录分组，含免费和订阅内容。": (
    "Grouped by Marketplace listing, including free and subscription items.",
    "無料やサブスクリプションを含むマーケットプレイスの商品別に表示します。",
  ),
  "查看我的库": ("View my library", "マイライブラリを表示"),
  "查看我的库和已安装模组": ("View library and local mods", "ライブラリとローカル Mod を表示"),
  "没有符合条件的隐藏模组": ("No matching hidden mods", "該当する非表示の Mod なし"),
  "暂无匹配的模组": ("No matching mods", "該当する Mod なし"),
  "隐藏不影响世界中的启用状态。": (
    "Hidden mods keep their current status in each world.",
    "非表示にしてもワールドでの有効状態は変わりません。",
  ),
  "本机暂无匹配的商城包。可在「账户与商店 → 我的库」查看未下载的模组。": (
    "No matching local Marketplace packs. See Account & Store → My Library for available downloads.",
    "該当するローカル商品はありません。「アカウントとストア → マイライブラリ」で未取得の Mod を確認できます。",
  ),
  "试试其他分类，或拖入模组安装包。": (
    "Try a different category or drop a mod file here.",
    "別のカテゴリを選ぶか Mod ファイルをドロップしてください。",
  ),
  "将模组文件或文件夹拖入窗口安装": (
    "Drop mod files or folders anywhere in this window to install",
    "Mod ファイルやフォルダーをウィンドウにドロップして導入",
  ),
  "松开即可安装模组": ("Drop to install mods", "ドロップして Mod を導入"),
  "不支持此文件": ("Unsupported file", "対応していないファイルです"),
  ".mcaddon  .mcpack  .zip  或含 manifest.json 的文件夹": (
    ".mcaddon  .mcpack  .zip  or a folder containing manifest.json",
    ".mcaddon  .mcpack  .zip  または manifest.json を含むフォルダー",
  ),
  "安装前请先保存并退出游戏。": (
    "Save and quit the game before installing.",
    "導入する前にゲームを保存して終了してください。",
  ),
  "补齐": ("Complete", "補完"),
  "启用": ("Enable", "有効化"),
  "行为": ("Behavior", "行動"),
  "资源": ("Resource", "リソース"),
  "移入回收站": ("Move to trash", "ごみ箱へ移動"),
  "取消隐藏": ("Unhide", "再表示"),
  "整套停用": ("Disable set", "一括で無効化"),
  "补齐配套包": ("Enable linked packs", "関連パックも有効化"),
  "详情与子包": ("Details & subpacks", "詳細とサブパック"),
  "在库中查看": ("View in library", "ライブラリで表示"),
  "更新或覆盖安装": ("Update or overwrite", "更新または上書き"),
  "隐藏模组": ("Hide mod", "Mod を非表示"),
  "载入顺序": ("Load order", "読み込み順"),
  "存为预设": ("Save preset", "保存"),
  "隐藏 {0} 项": ("{0} hidden", "{0} 件非表示"),
  "按{0}顺序显示": ("Show {0} order", "{0}の順で表示"),
  "暂无可见模组": ("No visible mods", "表示する Mod なし"),
  "请选择世界": ("Select a world", "ワールドを選択"),
  "隐藏模组仍按原顺序生效。": (
    "Hidden mods remain active in their original order.",
    "非表示の Mod も元の順序で動作します。",
  ),
  "从模组库启用后，可在此调整当前列表的顺序。": (
    "Enable mods in the mod library, then drag to change their load order.",
    "ライブラリから有効にした Mod の読み込み順をここで変更できます。",
  ),
  "配套未启用": ("Missing links", "未連動"),
  "上移": ("Move up", "上へ"),
  "下移": ("Move down", "下へ"),
  "撤销": ("Undo", "元に戻す"),
  "撤销全部未应用的调整": ("Undo all pending changes", "未適用の変更をすべて元に戻す"),
  "已同步": ("In sync", "同期済み"),
  "更多操作": ("More options", "その他の操作"),
  "关闭": ("Close", "閉じる"),
  "取消": ("Cancel", "キャンセル"),
  "请输入 1 到 64 个字符的世界名称。": (
    "Enter a world name of 1 to 64 characters.",
    "ワールド名を 1～64 文字で入力してください。",
  ),
  "无效的游戏难度。": ("Invalid difficulty.", "難易度が無効です。"),
  "已有同名世界，请更换名称。": (
    "A world with this name exists. Choose another name.",
    "同名のワールドがあります。別の名前にしてください。",
  ),
  "存档回读失败。": ("Could not read back the save.", "保存データを再読み込みできません。"),
  "目录冲突，请重试。": (
    "Folder conflict. Please try again.",
    "フォルダーが競合しています。もう一度お試しください。",
  ),
  "登录代码已过期，请重新登录。": (
    "Code expired. Sign in again.",
    "コードの有効期限が切れました。再度サインインしてください。",
  ),
  "已取消微软授权。": (
    "Microsoft authorization cancelled.",
    "Microsoft の認証をキャンセルしました。",
  ),
  "微软未签发登录代码。请核对应用 ID、个人微软账户支持和公共客户端流设置。": (
    "Microsoft did not issue a code. Check the app ID, personal account support and public client flows.",
    "Microsoft がコードを発行しませんでした。アプリ ID、個人アカウント対応、パブリッククライアントフローを確認してください。",
  ),
  "无法连接到服务，请检查网络后重试。": (
    "Cannot connect. Check your network and try again.",
    "接続できません。ネットワークを確認して再試行してください。",
  ),
  "微软授权未完成，请检查应用是否支持个人账户设备代码登录。": (
    "Authorization incomplete. Check support for personal accounts and device code sign-in.",
    "認証が完了していません。個人アカウントとデバイスコード認証への対応を確認してください。",
  ),
  "服务返回了无法识别的数据，无法确认登录状态。": (
    "Unknown service response. Cannot verify sign-in.",
    "サービスからの応答を認識できず、サインインを確認できません。",
  ),
  "未取得有效的基岩版会话。请核对游戏版本和应用的 Minecraft 服务权限。": (
    "Invalid Bedrock session. Check game version and app access to Minecraft services.",
    "有効なセッションがありません。ゲームのバージョンと Minecraft サービスへのアクセス権を確認してください。",
  ),
  "微软已授权。请用同一个微软账号在 Xbox 官网核对玩家资料，再重新登录。": (
    "Microsoft authorization succeeded. Verify the profile on Xbox with the same account and sign in again.",
    "Microsoft 認証が完了しました。同じアカウントで Xbox サイトのプロフィールを確認し、再度サインインしてください。",
  ),
  "Xbox 未签发用于 PlayFab 的授权。请检查 Xbox 账号状态和应用访问该服务的权限。": (
    "Xbox could not authorize PlayFab. Check your Xbox account and app permissions.",
    "Xbox が PlayFab を認証できません。Xbox アカウントとアプリの権限を確認してください。",
  ),
  "未能确认基岩版服务地址。请核对游戏版本或稍后重试。": (
    "Cannot verify Bedrock services. Check the game version or try later.",
    "統合版の接続先を確認できません。ゲームのバージョンを確認するか後でお試しください。",
  ),
  "未取得 PlayFab 会话。请确认此 Xbox 账号已在基岩版中使用过，并检查应用授权。": (
    "No PlayFab session. Check that you have played Bedrock on this Xbox account and authorized the app.",
    "PlayFab セッションを取得できません。この Xbox アカウントでの統合版の利用とアプリの権限を確認してください。",
  ),
  "无法建立基岩版会话。请核对游戏版本和应用的 Minecraft 服务权限。": (
    "Cannot start a Bedrock session. Check game version and app access to Minecraft services.",
    "統合版に接続できません。ゲームのバージョンと Minecraft サービスへのアクセス権を確認してください。",
  ),
  "连接超时或网络不可用，请检查网络后重试。": (
    "Timeout or connection unavailable. Check your network.",
    "タイムアウトまたは接続エラーです。ネットワークを確認してください。",
  ),
  "服务返回的数据格式无法识别，请稍后重试。": (
    "Unrecognized response. Try again later.",
    "応答形式を認識できません。後でお試しください。",
  ),
  "请求过于频繁，请稍后再试。": (
    "Too many requests. Try again later.",
    "リクエストが多すぎます。後でお試しください。",
  ),
  "服务暂时不可用，请稍后再试。": (
    "Service unavailable. Try again later.",
    "現在サービスを利用できません。後でお試しください。",
  ),
  "无法保存加密数据，请检查本机目录权限。": (
    "Cannot save encrypted data. Check folder permissions.",
    "暗号化データを保存できません。フォルダーのアクセス許可を確認してください。",
  ),
  "本次未取得续期授权。已保存清单，下次需重新登录。": (
    "Renewal unavailable. Library saved. Sign in again next time.",
    "自動更新できません。ライブラリを保存しました。次回は再度サインインしてください。",
  ),
  "请先登录微软账户。": (
    "Sign in to your Microsoft account first.",
    "先に Microsoft アカウントでサインインしてください。",
  ),
  "未能同步库，请检查网络或稍后重试。": (
    "Cannot sync library. Check your connection or try later.",
    "ライブラリを同期できません。接続を確認するか後でお試しください。",
  ),
  "旧登录记录未能清除，请退出账号后重试。": (
    "Cannot clear previous sign-in. Sign out and try again.",
    "以前のサインイン情報を消去できません。サインアウトして再試行してください。",
  ),
  "微软要求重新验证，请重新登录。": (
    "Microsoft requires verification. Sign in again.",
    "Microsoft の再認証が必要です。もう一度サインインしてください。",
  ),
  "未能连接微软服务，将自动重试。": (
    "Cannot reach Microsoft. Will retry automatically.",
    "Microsoft に接続できません。自動的に再試行します。",
  ),
  "Xbox 玩家": ("Xbox player", "Xbox プレイヤー"),
  "游戏目录标识无效。": ("Invalid game folder ID.", "ゲームフォルダー ID が無効です。"),
  "无法读取本机加密记录，请使用原 Windows 用户或重新登录。": (
    "Cannot read encrypted data. Use the original Windows user or sign in again.",
    "暗号化データを読み取れません。元の Windows ユーザーを使うか再度サインインしてください。",
  ),
  "无法移除本机加密记录，请检查目录权限并重试。": (
    "Cannot remove encrypted data. Check folder permissions and try again.",
    "暗号化データを削除できません。フォルダーのアクセス許可を確認してください。",
  ),
  "请填写方块仓的公开应用 ID 和有效游戏版本。": (
    "Enter a public client ID for BlockDock and a valid game version.",
    "BlockDock のパブリッククライアント ID と有効なゲームバージョンを入力してください。",
  ),
  "请先关联本机账号目录。": (
    "Link a local account folder first.",
    "先にローカルのアカウントフォルダーを関連付けてください。",
  ),
  "请重新登录微软账户。": (
    "Sign in to your Microsoft account again.",
    "Microsoft アカウントで再度サインインしてください。",
  ),
  "微软返回了未识别的验证地址。方块仓已停止登录，请更新程序或报告此问题。": (
    "Microsoft returned an unknown verification URL. Sign-in stopped. Update BlockDock or report the problem.",
    "Microsoft から不明な認証 URL が返されたため中止しました。BlockDock を更新するか問題を報告してください。",
  ),
  "微软返回的登录代码格式无法识别。请重新请求代码。": (
    "Unknown Microsoft code format. Request a new code.",
    "Microsoft のコード形式を認識できません。コードを再発行してください。",
  ),
  "自动续期时出现异常，请稍后重试。": (
    "Automatic renewal failed. Try again later.",
    "自動更新に失敗しました。後でお試しください。",
  ),
  "账户操作未完成，请稍后重试。": (
    "Account action incomplete. Try again later.",
    "アカウント操作が完了しませんでした。後でお試しください。",
  ),
  "未知账户操作。": ("Unknown account action.", "不明なアカウント操作です。"),
  "账户操作失败，请重新登录。": (
    "Account action failed. Sign in again.",
    "アカウント操作に失敗しました。再度サインインしてください。",
  ),
  "参数无效": ("Invalid parameters", "無効なパラメーター"),
  "无法启动基岩版，请检查 Minecraft 安装和协议关联。": (
    "Cannot launch Bedrock. Check Minecraft installation and protocol associations.",
    "統合版を起動できません。Minecraft のインストールとプロトコルの関連付けを確認してください。",
  ),
  "无法打开官网，请检查系统默认浏览器。": (
    "Cannot open the website. Check your default browser.",
    "公式サイトを開けません。既定のブラウザーを確認してください。",
  ),
  "无法打开网页，请在 Windows 设置中检查默认浏览器。": (
    "Cannot open the page. Check your default browser in Windows settings.",
    "ページを開けません。Windows 設定で既定のブラウザーを確認してください。",
  ),
  "界面语言": ("Language", "表示言語"),
  "语言设置未保存": ("Language preference could not be saved", "言語設定を保存できませんでした"),
  "正式版  UWP": ("Release  UWP", "通常版  UWP"),
  "预览版  UWP": ("Preview  UWP", "プレビュー  UWP"),
  "「{0}」已更新": ("Updated {0}", "「{0}」を更新しました"),
  "「{0}」已安装": ("Installed {0}", "「{0}」をインストールしました"),
};

// 扫描、下载等后台任务的结果可跨语言切换复用，参数也可以是另一条消息。
class LocalizedText {
  final String key;
  final List<Object?> args;
  const LocalizedText(this.key, [this.args = const []]);
  String get value => tr(key, args);
  @override
  String toString() => value;
}
