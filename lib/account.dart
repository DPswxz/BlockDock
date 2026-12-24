part of 'main.dart';

Shelf _readShelf((Layout, Preferences, List<World>, Library) args) =>
    Shelf.scan(args.$1, args.$2, args.$3, args.$4);

CacheUsage _clearDownloads(String home) => DownloadCache(home).clear();

extension _Account on _HomeState {
  Future<void> openAccount() async {
    if (showAccount) return;
    repaint(() {
      showAccount = true;
      shelfTab = market.active ? 3 : 0;
      installedOrigin = null;
      offerFilter = AccountFilter.mods;
      shelf = Shelf.empty;
      accountSearch.clear();
    });
    await refreshShelf();
    if (mounted) checkVisibleLinks();
  }

  Future<void> refreshShelf() => work(tr('检查商店下载与世界历史'), () async {
    await refresh(keep: true);
  });

  void closeAccount() => repaint(() => showAccount = false);

  Future<void> accountPage(String page) async {
    try {
      await _native.invokeMethod<void>('openBrowser', page);
    } on PlatformException catch (e) {
      if (mounted) {
        await message(
          tr('默认浏览器未打开'),
          e.message != null
              ? nativeText(e.message!)
              : tr('请检查 Windows 默认浏览器设置。'),
        );
      }
    } catch (_) {
      if (mounted) {
        await message(tr('默认浏览器未打开'), tr('请在 Windows 设置中指定默认浏览器，再重试。'));
      }
    }
  }

  Future<void> reinstall(TrashItem item) => work(tr('正在恢复整套商店文件'), () async {
    if (layout == null) throw Problem(tr('请先选择游戏目录。'));
    await _compute(_restore, (layout!, prefs, item));
    await refresh(keep: true);
    repaint(() {
      shelfTab = 0;
      installedOrigin = null;
      accountSearch.clear();
      top(accountScroll);
    });
    flash(tr("已恢复「{0}」的本机文件，游戏会核验使用权", [item.mod.name]));
  });

  Future<void> manageDownloads() async {
    if (busy != null) return;
    final storage = DownloadCache(prefs.home);
    final CacheUsage usage;
    try {
      usage = storage.usage();
    } on FileSystemException {
      await message(tr('无法读取缓存'), tr('请检查本机下载缓存目录的访问权限。'));
      return;
    }
    if (!mounted) return;
    final clear = await showDialog<bool>(
      context: context,
      builder: (ctx) => sheet(
        ctx,
        tr('下载缓存'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            txt(
              tr("{0}  ·  {1} 个文件", [sizeText(usage.bytes), usage.count]),
              18,
              diamond,
              heavy,
            ),
            gap(10),
            LinearProgressIndicator(
              value: (usage.bytes / storage.maxBytes).clamp(0.0, 1.0),
              color: diamond,
              backgroundColor: edge,
            ),
            gap(12),
            note(tr('完整附件可在重试和重装时复用。缓存上限 4 GB，优先清理最久未使用的文件。')),
            gap(10),
            note(tr('清理会移除本机方块仓中各账号的下载缓存，不影响已安装的模组、世界或登录信息。')),
          ],
        ),
        submit: usage.count > 0 ? tr('清空缓存') : null,
        submitIcon: Icons.delete_outline_rounded,
        danger: true,
        confirm: () => Navigator.pop(ctx, true),
      ),
    );
    if (clear != true || !mounted) return;
    if (!await ask(
      tr('清空下载缓存？'),
      tr("将释放约 {0}。重试安装时需要重新下载。", [sizeText(usage.bytes)]),
      tr('确认清空'),
      danger: true,
    )) {
      return;
    }
    if (!mounted) return;
    await work(tr('正在清理下载缓存'), () async {
      final left = await _compute(_clearDownloads, prefs.home);
      if (left.count != 0) {
        throw Problem(tr("仍有 {0} 个缓存文件被占用，请稍后重试。", [left.count]));
      }
      flash(tr('已清空下载缓存'));
    });
  }

  Widget accountBanner(bool narrow) {
    return ClipRRect(
      borderRadius: round(14),
      child: CustomPaint(
        painter: const Mineshaft(),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
            narrow ? 17 : 24,
            narrow ? 14 : 21,
            16,
            narrow ? 14 : 21,
          ),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xb8121111), Color(0x8c151311), Color(0x00151311)],
              stops: [0, .48, 1],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  sym(Icons.account_circle_outlined, narrow ? 23 : 27, accent),
                  gap(9),
                  txt(tr('账户与商店'), narrow ? 20 : 24, ink, heavy),
                ],
              ),
              gap(6),
              txt(
                market.hasList || market.connected
                    ? '${market.name == 'Xbox 玩家' ? tr(market.name) : market.name}  ·  ${market.showingCache ? tr("缓存") : tr("最近同步")}  ${market.updated == null ? tr("尚未同步") : stamp(market.updated!)}${market.renewable && market.saved ? tr("  ·  自动登录已开启") : ""}'
                    : market.loading
                    ? tr('正在连接微软账户，请在「库」查看进度。')
                    : tr('登录后查看我的库，按包 ID 匹配本机文件。'),
                narrow ? 12 : 13,
                ink,
              ),
              gap(narrow ? 11 : 16),
              Row(
                children: [
                  action(
                    market.connected || market.hasList
                        ? tr('我的库')
                        : market.loading
                        ? tr('查看登录进度')
                        : tr('登录微软账号'),
                    market.connected
                        ? Icons.cloud_outlined
                        : Icons.login_rounded,
                    () {
                      selectShelf(3);
                      if (!market.loading &&
                          !market.connected &&
                          !market.hasList) {
                        configureMarket();
                      }
                    },
                    primary: true,
                  ),
                  gap(9),
                  action(
                    tr('账户官网'),
                    Icons.manage_accounts_outlined,
                    () => accountPage('microsoft'),
                    tip: tr('使用默认浏览器打开微软账户官网'),
                  ),
                  gap(9),
                  action(
                    tr('浏览商城'),
                    Icons.storefront_outlined,
                    () => accountPage('marketplace'),
                    tip: tr('使用默认浏览器打开 Minecraft 中文商城'),
                  ),
                  gap(8),
                  square(
                    Icons.inventory_2_outlined,
                    tr('下载缓存'),
                    manageDownloads,
                    fill: tile,
                    size: 36,
                  ),
                  gap(8),
                  square(
                    Icons.help_outline_rounded,
                    tr('账户与下载说明'),
                    () => message(
                      tr('账户与下载说明'),
                      tr(
                            '登录和官网链接会在 Windows 默认浏览器中打开。请核对浏览器里选择的微软账号。断开方块仓不会退出浏览器或游戏中的账号。\n\n',
                          ) +
                          tr(
                            '「登录微软账号」会请求独立的 Xbox 授权。请核对微软页面中的应用名称。库默认显示模组、世界和混搭包。装扮、礼包、其他内容和待核对的商品可在「其它」中查看。启用自动登录后，方块仓会按游戏目录加密保存续期凭证和清单。点「退出登录」可清除当前目录的记录。\n\n',
                          ) +
                          tr(
                            '点「下载并安装」或「更新」可查看预计大小和版本。确认后才下载，校验通过后自动安装。没有直装文件时可打开「下载方式」，选择浏览商品页或在基岩版内下载。已移入方块仓回收站的商店文件可直接恢复。',
                          ),
                    ),
                    fill: tile,
                    size: 36,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget accountCenter(bool slim) {
    final narrow = slim || MediaQuery.sizeOf(context).height < 680;
    final installed = groups.list
        .where((m) => m.origin != null && !m.hidden(prefs.hidden))
        .toList();
    final stored = shelf.restorable
        .where((r) => !r.mod.hidden(prefs.hidden))
        .toList();
    final missing = shelf.missing
        .where((m) => !prefs.hidden.contains(m.id))
        .toList();
    final q = accountSearch.text.trim().toLowerCase();
    final catalog = shelfTab == 3 && market.hasList
        ? _accountMatches().toList()
        : const <OfferMatch>[];
    final groupSize = catalog
        .where((row) => row.inOther == (offerFilter == AccountFilter.other))
        .length;
    bool matches(Mod m) => m.matchesSearch(q, prefs.categories);
    final selected = installed
        .where(
          (m) =>
              (installedOrigin == null || installedOrigin == m.origin) &&
              matches(m),
        )
        .toList();
    final rows = <Object>[
      if (shelfTab == 0) ...selected,
      if (shelfTab == 1) ...stored.where((r) => matches(r.mod)),
      if (shelfTab == 2)
        ...missing.where(
          (r) => '${r.name} ${r.id} ${r.version} ${r.worlds.join(' ')}'
              .toLowerCase()
              .contains(q),
        ),
    ];
    final total = selected.map((m) => m.bytes(sizes));
    final sum =
        selected.any((m) => m.parts.any((x) => !sizes.containsKey(x.path)))
        ? tr('统计中')
        : '${total.contains(null) ? '≥ ' : ''}${sizeText(total.fold<int>(0, (n, v) => n + (v ?? 0)))}';
    final pad = slim ? 12.0 : 18.0;
    final errors = [...library.warnings, ...shelf.warnings];
    return Column(
      children: [
        accountBanner(narrow),
        gap(narrow ? 11 : 17),
        Expanded(
          child: Container(
            decoration: box(panel, border: edge, radius: 15),
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, narrow ? 10 : 15, pad, 11),
                  child: Row(
                    children: [
                      txt(
                        [
                          tr('本机模组'),
                          tr('可恢复的商店模组'),
                          tr('缺失记录'),
                          tr('我的库'),
                        ][shelfTab],
                        16,
                        ink,
                        bold,
                      ),
                      gap(10),
                      if (shelfTab == 0)
                        badge(sum, diamond)
                      else if (shelfTab != 3)
                        badge(tr("{0} 项", [rows.length]), diamond)
                      else if (market.showingCache)
                        badge(tr("缓存 · {0} 项", [groupSize]), peach)
                      else if (market.connected)
                        badge(tr("{0} 项", [groupSize]), diamond)
                      else
                        badge(market.loading ? tr('连接中') : tr('未连接'), peach),
                      gap(8),
                      Expanded(
                        child: hint(
                          layout?.account ?? tr('尚未关联本机游戏目录'),
                          txt(
                            layout == null
                                ? tr('未选择游戏目录')
                                : tr("{0}  ·  {1} 个世界", [
                                    layout!.title,
                                    worlds.length,
                                  ]),
                            12,
                            muted,
                          ),
                        ),
                      ),
                      if (errors.isNotEmpty)
                        square(
                          Icons.warning_amber_rounded,
                          tr('读取提示'),
                          () => message(tr('读取提示'), errors.join('\n')),
                          color: peach,
                        ),
                      action(
                        tr('切换目录'),
                        Icons.folder_open_outlined,
                        settings,
                        quiet: true,
                        height: 33,
                      ),
                      square(Icons.refresh_rounded, tr('刷新本机记录'), refreshShelf),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Row(
                    children: [
                      tabs(
                        [
                          tr("本机已安装 {0}", [installed.length]),
                          tr("可恢复 {0}", [stored.length]),
                          tr("缺失记录 {0}", [missing.length]),
                          tr('库'),
                        ],
                        shelfTab,
                        selectShelf,
                      ),
                      gap(12),
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            controller: accountSearch,
                            style: font(13),
                            onChanged: (_) {
                              top(accountScroll);
                              repaint();
                            },
                            decoration: InputDecoration(
                              hintText: shelfTab == 3
                                  ? tr('搜索名称、作者或 ID')
                                  : tr('搜索名称或 UUID'),
                              prefixIcon: sym(Icons.search_rounded, 18, dim),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 36,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 10,
                              ),
                              suffixIcon: q.isEmpty
                                  ? null
                                  : square(
                                      Icons.close_rounded,
                                      tr('清空搜索'),
                                      () => repaint(accountSearch.clear),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (shelfTab == 3)
                  Expanded(child: cloudBody(q, catalog))
                else ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(pad, 12, pad, 12),
                    child: Row(
                      children: [
                        if (shelfTab == 0) ...[
                          tabs(
                            [
                              tr('全部'),
                              for (final v in ModOrigin.values)
                                '${v.label} ${installed.where((m) => m.origin == v).length}',
                            ],
                            installedOrigin == null
                                ? 0
                                : installedOrigin!.index + 1,
                            (i) {
                              top(accountScroll);
                              repaint(
                                () => installedOrigin = i == 0
                                    ? null
                                    : ModOrigin.values[i - 1],
                              );
                            },
                          ),
                          gap(12),
                        ],
                        sym(Icons.info_outline_rounded, 15, diamond),
                        gap(7),
                        Expanded(
                          child: txt(
                            [
                              tr('第三方含共享包、开发包及当前世界内的普通模组。官方购买含免费和订阅内容。'),
                              tr('恢复回收站里的原文件，无需启动游戏。恢复后仍需游戏核验授权。'),
                              tr('仅列出存档引用过但找不到对应版本的包，含本地模组和旧版本，不能证明已购买。'),
                            ][shelfTab],
                            12,
                            muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: rows.isEmpty
                        ? empty(
                            [
                              Icons.inventory_2_outlined,
                              Icons.restore_rounded,
                              Icons.history_rounded,
                            ][shelfTab],
                            q.isNotEmpty
                                ? tr('没有匹配结果')
                                : [
                                    tr('暂无匹配的本机模组'),
                                    tr('没有可恢复的商店模组'),
                                    tr('未发现缺失的包'),
                                  ][shelfTab],
                            q.isNotEmpty
                                ? tr('请更换关键词或清空搜索。')
                                : [
                                    tr('试试选择「全部」，或检查隐藏列表和当前游戏目录。'),
                                    tr('通过方块仓移入回收站的商店文件可以在此一键恢复。'),
                                    tr('此处仅检查所选游戏目录下的世界记录。'),
                                  ][shelfTab],
                          )
                        : ListView.separated(
                            controller: accountScroll,
                            padding: EdgeInsets.symmetric(
                              horizontal: pad - 6,
                              vertical: 3,
                            ),
                            itemCount: rows.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (_, i) {
                              final row = rows[i];
                              if (row is Mod) {
                                return modRow(row, false, account: true);
                              }
                              if (row is TrashItem) return restoreRow(row);
                              return pastRow(row as PastPack);
                            },
                          ),
                  ),
                ],
                const Divider(),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad, vertical: 10),
                  child: Row(
                    children: [
                      action(
                        tr('返回模组库'),
                        Icons.arrow_back_rounded,
                        closeAccount,
                      ),
                      gap(12),
                      Expanded(
                        child: txt(
                          world == null
                              ? tr('未选择世界')
                              : tr("当前世界  ·  {0}", [world!.name]),
                          12.5,
                          muted,
                        ),
                      ),
                      if (dirty) ...[badge(tr('待应用'), peach), gap(9)],
                      action(
                        tr('应用到世界'),
                        Icons.check_rounded,
                        dirty && editable ? applyDraft : null,
                        primary: dirty,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget restoreRow(TrashItem item) {
    final mod = item.mod;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 14),
      child: Row(
        children: [
          iconForMod(mod, 47),
          gap(13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt(mod.name, 14, ink, bold),
                gap(5),
                txt(
                  [
                    'v${mod.main.version}',
                    for (final x in mod.parts) '${x.kind.label} ${spaceOf(x)}',
                  ].join('   ·   '),
                  12.5,
                  muted,
                ),
              ],
            ),
          ),
          gap(10),
          action(
            tr('一键恢复'),
            Icons.restore_rounded,
            () => reinstall(item),
            primary: true,
          ),
        ],
      ),
    );
  }

  Widget pastRow(PastPack x) {
    final c = x.kind == Kind.behavior ? copper : diamond;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 45,
            height: 45,
            decoration: box(tile),
            child: sym(Icons.history_rounded, 24, c),
          ),
          gap(13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt(x.name, 14, ink, bold),
                gap(5),
                txt(
                  '${x.kind.label}   ·   v${x.version}   ·   ${x.worlds.join('、')}',
                  12.5,
                  muted,
                ),
              ],
            ),
          ),
          gap(10),
          action(
            tr('查看记录'),
            Icons.info_outline_rounded,
            () => message(
              x.name,
              tr(
                "{0}  ·  v{1}\n{2}\n\n相关世界\n{3}\n\n本机找不到此版本。普通模组可以从模组库导入安装文件。商店内容需在游戏中核实授权并下载。",
                [x.kind.label, x.version, x.id, x.worlds.join('\n')],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
