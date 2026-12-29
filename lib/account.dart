part of 'main.dart';

enum _ShelfTab { library, installed }

// 库仍需要回收站匹配，但无需为已移除的历史标签遍历所有世界。
Shelf _readShelf((Layout, Preferences, Library) args) =>
    Shelf.scan(args.$1, args.$2, const [], args.$3);

(StoreStamp?, bool) _checkFiles((Layout, String?, String) args) =>
    (libraryStamp(args.$1, args.$2, args.$3), gameRunning());

CacheUsage _clearDownloads(String home) => DownloadCache(home).clear();

extension _Account on _HomeState {
  // 侧栏入口与刷新按钮负责同步。页内导航和查看单个商品只使用当前快照。
  Future<void> openAccount({bool sync = false}) async {
    if (market.hasList) _bindSizeCache(layout?.key);
    if (showAccount) {
      selectShelf(_ShelfTab.library);
    } else {
      repaint(() {
        showAccount = true;
        _accountHidden = false;
        shelfTab = _ShelfTab.library;
        installedOrigin = null;
        offerFilter = AccountFilter.mods;
        accountSearch.clear();
      });
    }
    if (sync) await _compareShelf();
  }

  Future<void> _compareShelf() async {
    if (_comparingLocal || busy != null) return;
    _comparingLocal = true;
    final base = layout;
    final source = library;
    final previous = _localStamp;
    bool current() =>
        mounted &&
        showAccount &&
        busy == null &&
        identical(library, source) &&
        identical(base, layout);
    try {
      if (base != null) {
        final (stamp, running) = await _compute(_checkFiles, (
          base,
          world?.path,
          prefs.trashRoot(base),
        ));
        if (!current()) return;
        if (stamp == null || previous == null || !mapEquals(previous, stamp)) {
          // 保留未应用的调整。外部文件有改动才重建本机索引。
          await work(
            tr('刷新模组列表'),
            () => refresh(keep: true, keepFilters: true, incremental: true),
          );
          if (!mounted ||
              !showAccount ||
              layout?.key != base.key ||
              identical(library, source) ||
              busy != null) {
            return;
          }
          _pendingSizes = market.phase == 'done';
        } else {
          if (running != playing) repaint(() => playing = running);
          if (identical(shelf, Shelf.empty)) {
            // 初次进入仅补读取回收站，沿用启动时已经读过的世界、包和容量。
            final index = await _compute(_readShelf, (base, prefs, source));
            if (!current()) return;
            repaint(() => shelf = index);
            if (index.restorable.isNotEmpty || templates.isNotEmpty) {
              unawaited(measurePacks(previous: previous));
            }
          }
        }
      }
      if (_pendingSizes && market.phase == 'done') {
        _pendingSizes = false;
        unawaited(prepareOfferSizes());
      }
      if (market.canRefreshLibrary) {
        _reportUpdates = false;
        await market.refresh(compare: true);
      }
    } catch (e) {
      if (current()) await message(tr('操作未完成'), e.toString());
    } finally {
      _comparingLocal = false;
    }
  }

  Future<void> refreshShelf({bool report = false}) async {
    final key = layout?.key;
    final sync = market.canRefreshLibrary;
    await work(tr('刷新模组列表'), () async {
      await refresh(keep: true, keepFilters: true);
      if (!mounted || layout?.key != key) return;
      if (market.rateLimited) {
        flash(tr('商城请求受限，已暂停同步 5 分钟（HTTP 429）。'));
      } else if (sync && market.canRefreshLibrary) {
        _reportUpdates = report && inLibrary;
        await market.refresh();
      }
    });
  }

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
      shelfTab = _ShelfTab.installed;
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

  bool get _showSignOut =>
      market.hasList ||
      market.connected ||
      market.renewable ||
      (market.loading && market.saved);

  Widget accountBanner(bool narrow) {
    final spacing = narrow ? 6.0 : 9.0;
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
                    ? tr('正在连接微软账户，请在「我的库」查看进度。')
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
                      selectShelf(_ShelfTab.library);
                      if (!market.loading &&
                          !market.connected &&
                          !market.hasList) {
                        configureMarket();
                      }
                    },
                    primary: true,
                  ),
                  gap(spacing),
                  Flexible(
                    child: action(
                      tr('浏览商城'),
                      Icons.storefront_outlined,
                      () => accountPage('marketplace'),
                      tip: tr('使用默认浏览器打开 dpswxz.com/bedrock'),
                    ),
                  ),
                  if (_showSignOut) ...[
                    gap(spacing),
                    action(tr('退出登录'), Icons.logout_rounded, forgetMarket),
                  ],
                  gap(spacing),
                  square(
                    Icons.inventory_2_outlined,
                    tr('下载缓存'),
                    manageDownloads,
                    fill: tile,
                    size: 36,
                  ),
                  gap(spacing),
                  square(
                    Icons.help_outline_rounded,
                    tr('账户与下载说明'),
                    () => message(
                      tr('账户与下载说明'),
                      tr(
                            '登录和商城链接会在 Windows 默认浏览器中打开。请核对浏览器里选择的微软账号。断开方块仓不会退出浏览器或游戏中的账号。\n\n',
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

  ModVisibility _visibility(List<Mod> local, [List<OfferMatch>? offers]) =>
      ModVisibility(local, offers ?? _accountMatches(local), prefs.hidden);

  int? _hiddenBytes(HiddenEntry row) =>
      row.local?.bytes(sizes) ??
      (row.item == null ? null : _capacity(row.item!)?.bytes);

  Widget _hiddenList(
    List<HiddenEntry> rows, {
    required bool account,
    required bool slim,
  }) {
    if (rows.isEmpty) {
      return empty(
        Icons.visibility_off_outlined,
        tr('没有符合条件的隐藏模组'),
        tr('隐藏不影响世界中的启用状态。'),
      );
    }
    return ListView.separated(
      controller: account ? accountScroll : libraryScroll,
      padding: EdgeInsets.symmetric(horizontal: account ? 12 : 7, vertical: 4),
      itemCount: rows.length,
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (_, i) {
        final entry = rows[i];
        final local = entry.local;
        final item = entry.item;
        if (local != null && (!account || !inLibrary || item == null)) {
          return modRow(local, slim, account: account);
        }
        return offerRow(item!, _capacity(item), hidden: true);
      },
    );
  }

  Widget accountCenter(bool slim) {
    final narrow = slim || MediaQuery.sizeOf(context).height < 680;
    final mods = groups.list;
    final all = _accountMatches(mods).toList();
    final visibility = _visibility(mods, all);
    final installed = mods
        .where((m) => m.origin != null && !m.hidden(visibility.hidden))
        .toList();
    final q = accountSearch.text.trim().toLowerCase();
    final nHidden = visibility.entries.length;
    final hiddenRows = _accountHidden
        ? visibility.entries
              .where((entry) => entry.matches(q, prefs.categories))
              .toList()
        : <HiddenEntry>[];
    _accountOrder.sort(hiddenRows, _hiddenBytes);
    final matches = all
        .where((row) => !row.hidden(visibility.hidden) && row.matches(q))
        .toList();
    final updates = matches.where(AccountFilter.updates.accepts).length;
    final rows = matches.where(offerFilter.accepts).toList();
    final amounts = {for (final row in rows) row: _capacity(row)};
    _accountOrder.sort(rows, (row) => amounts[row]?.bytes);
    final groupSize = _accountHidden ? hiddenRows.length : rows.length;
    final selected = installed
        .where(
          (m) =>
              (installedOrigin == null || installedOrigin == m.origin) &&
              m.matchesSearch(q, prefs.categories),
        )
        .toList();
    _accountOrder.sort(selected, (m) => m.bytes(sizes));
    final sum = totalMB(
      _accountHidden
          ? hiddenRows.map(_hiddenBytes)
          : inLibrary
          ? amounts.values.map((size) => size?.bytes)
          : selected.map((m) => m.bytes(sizes)),
    );
    final sorted = _accountOrder != SizeOrder.normal;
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
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              flex: 3,
                              child: fitLabel(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    txt(
                                      _accountHidden
                                          ? tr('已隐藏')
                                          : inLibrary
                                          ? tr('商城内容')
                                          : tr('模组'),
                                      16,
                                      ink,
                                      bold,
                                    ),
                                    gap(10),
                                    if (_accountHidden)
                                      badge(tr("{0} 项", [groupSize]), diamond)
                                    else if (!inLibrary)
                                      badge(sum, diamond)
                                    else if (market.showingCache)
                                      badge(
                                        tr("缓存 · {0} 项", [groupSize]),
                                        peach,
                                      )
                                    else if (market.connected)
                                      badge(tr("{0} 项", [groupSize]), diamond)
                                    else
                                      badge(
                                        market.loading ? tr('连接中') : tr('未连接'),
                                        peach,
                                      ),
                                    if (_accountHidden ||
                                        (inLibrary && market.hasList)) ...[
                                      gap(7),
                                      hint(
                                        tr(
                                          '当前列表合计。已安装按本机占用，未安装按整套下载量。≥ 表示只统计了已知大小。',
                                        ),
                                        txt(sum, 12, diamond, bold),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            gap(8),
                            Flexible(
                              flex: 2,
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
                          ],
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
                        tr('刷新'),
                        Icons.sync_rounded,
                        () => refreshShelf(report: true),
                        loading: market.loading && market.hasList,
                        quiet: true,
                        height: 33,
                        tip: tr('刷新本机文件、同步库并检查更新'),
                      ),
                      gap(4),
                      action(
                        tr('切换目录'),
                        Icons.folder_open_outlined,
                        settings,
                        quiet: true,
                        height: 33,
                      ),
                      if (inLibrary &&
                          market.hasList &&
                          market.reauthorize) ...[
                        gap(4),
                        action(
                          tr('重新登录'),
                          Icons.login_rounded,
                          configureMarket,
                          height: 33,
                          primary: true,
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Row(
                    children: [
                      tabs(
                        [
                          tr('我的库'),
                          tr("已安装 {0}", [installed.length]),
                        ],
                        shelfTab.index,
                        (i) => selectShelf(_ShelfTab.values[i]),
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
                              hintText: inLibrary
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
                      if (!inLibrary ||
                          market.hasList ||
                          nHidden > 0 ||
                          _accountHidden) ...[
                        gap(7),
                        square(
                          switch (_accountOrder) {
                            SizeOrder.normal => Icons.sort_rounded,
                            SizeOrder.largest => Icons.arrow_downward_rounded,
                            SizeOrder.smallest => Icons.arrow_upward_rounded,
                          },
                          switch (_accountOrder) {
                            SizeOrder.normal => tr('按容量从大到小'),
                            SizeOrder.largest => tr('按容量从小到大'),
                            SizeOrder.smallest => tr('恢复默认排序'),
                          },
                          () {
                            top(accountScroll);
                            repaint(() => _accountOrder = _accountOrder.next);
                          },
                          size: 34,
                          fill: sorted ? accentPanel : tile,
                          color: sorted ? accent : muted,
                        ),
                        gap(7),
                        hiddenToggle(
                          _accountHidden,
                          nHidden,
                          narrow,
                          inLibrary ? tr('返回我的库') : tr('返回已安装'),
                          () {
                            top(accountScroll);
                            repaint(() {
                              _accountHidden = !_accountHidden;
                              accountSearch.clear();
                              installedOrigin = null;
                              offerFilter = AccountFilter.mods;
                              _reportUpdates = false;
                            });
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                if (_accountHidden) ...[
                  gap(12),
                  const Divider(),
                  Expanded(
                    child: _hiddenList(hiddenRows, account: true, slim: false),
                  ),
                ] else if (inLibrary)
                  Expanded(child: cloudBody(q, rows, amounts, updates))
                else ...[
                  Padding(
                    padding: EdgeInsets.fromLTRB(pad, 12, pad, 12),
                    child: Row(
                      children: [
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
                        sym(Icons.info_outline_rounded, 15, diamond),
                        gap(7),
                        Expanded(
                          child: txt(
                            tr('市场包括免费和订阅内容。外部包括共享包、开发包及世界内的普通模组。'),
                            12,
                            muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: selected.isEmpty
                        ? empty(
                            Icons.inventory_2_outlined,
                            q.isNotEmpty ? tr('没有匹配结果') : tr('暂无匹配的模组'),
                            q.isNotEmpty
                                ? tr('请更换关键词或清空搜索。')
                                : tr('试试选择「全部」，或检查隐藏列表和当前游戏目录。'),
                          )
                        : ListView.separated(
                            controller: accountScroll,
                            padding: EdgeInsets.symmetric(
                              horizontal: pad - 6,
                              vertical: 3,
                            ),
                            itemCount: selected.length,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (_, i) =>
                                modRow(selected[i], false, account: true),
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
}
