part of 'main.dart';

extension _CloudView on _HomeState {
  void selectShelf(_ShelfTab value) {
    // 页内切换复用已有清单，重复点击时保留搜索、筛选和滚动位置。
    if (shelfTab == value) return;
    _showShelf(value);
  }

  void _showShelf(_ShelfTab value) {
    top(accountScroll);
    repaint(() {
      shelfTab = value;
      _accountHidden = false;
      _reportUpdates = false;
      installedOrigin = null;
      accountSearch.clear();
      offerFilter = AccountFilter.mods;
    });
  }

  Future<void> forgetMarket() async {
    if (!await ask(
      tr('退出当前账号？'),
      tr('将删除当前游戏目录的加密登录凭证和商城清单缓存。模组、存档、预设以及浏览器里的登录状态会保留。'),
      tr('退出并清除'),
    )) {
      return;
    }
    final scope = market.scope;
    if (scope != null) {
      (_covers ?? OfferCovers(prefs.home, scope)).dispose(clear: true);
      _covers = null;
    }
    await market.logout();
    _sizeCache?.clear();
    if (mounted) {
      repaint(() {
        _accountHidden = false;
        accountSearch.clear();
        offerFilter = AccountFilter.mods;
      });
    }
  }

  String get _releaseId => widget.publicClientId.trim();
  bool get _directLogin => validApplication(_releaseId);

  Future<void> configureMarket() async {
    if (market.loading) return;
    var id = market.appId.isEmpty
        ? (Platform.environment['BLOCKDOCK_CLIENT_ID'] ?? '').trim()
        : market.appId;
    var version = market.version;
    final savedApp = File(p.join(prefs.home, 'public-client-id.txt'));
    try {
      if (id.isEmpty && savedApp.existsSync() && savedApp.lengthSync() < 128) {
        final value = savedApp.readAsStringSync().trim();
        if (validApplication(value)) id = value;
      }
    } catch (_) {
      // 配置文件不可用时仍允许手动输入。
    }
    // 常规登录只使用构建时明确提供的公开 ID，旧的本机设置仍可在高级选项中使用。
    var advanced = !_directLogin;
    var remember = savedApp.existsSync() && id.isNotEmpty;
    if (id.isEmpty && _directLogin) id = _releaseId;
    final defaultVersion = version;
    var autoLogin = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => sheet(
          ctx,
          tr('登录微软账号'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              note(tr('使用默认浏览器授权 Xbox 登录。自动登录需要微软的离线访问权限，不保存密码。'), color: ink),
              if (_directLogin) ...[
                gap(8),
                note(tr('请在微软官网输入方块仓显示的代码，核对应用名称后，用自己的微软账号授权。')),
                gap(8),
                action(
                  advanced ? tr('使用默认登录') : tr('高级设置'),
                  advanced ? Icons.arrow_back_rounded : Icons.tune_rounded,
                  () => update(() => advanced = !advanced),
                  quiet: true,
                ),
              ],
              if (advanced) ...[
                gap(14),
                field(
                  tr('应用程序（客户端）ID'),
                  TextFormField(
                    initialValue: id,
                    autofocus: id.isEmpty,
                    style: font(13),
                    decoration: InputDecoration(
                      hintText: tr('填写方块仓在 Microsoft Entra 中注册的应用 ID'),
                      errorText: id.isNotEmpty && !validApplication(id)
                          ? tr('请输入有效的应用 ID，不能填写邮箱、密码或密钥。')
                          : null,
                    ),
                    onChanged: (v) => update(() => id = v.trim()),
                  ),
                ),
                CheckboxListTile(
                  value: remember,
                  onChanged: (v) => update(() => remember = v ?? false),
                  title: txt(tr('在此电脑记住公开的应用 ID'), 13, muted),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  checkColor: bg,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
              CheckboxListTile(
                value: autoLogin,
                onChanged: (v) => update(() => autoLogin = v ?? false),
                title: txt(tr('加密保存登录，自动续期并缓存商城清单'), 13, ink, med),
                subtitle: note(tr('保存在当前 Windows 用户下，重启和升级后仍有效。共享电脑可取消勾选。')),
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeColor: accent,
                checkColor: bg,
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (advanced) ...[
                field(
                  tr('基岩版版本'),
                  TextFormField(
                    initialValue: version,
                    style: font(13),
                    onChanged: (v) => update(() => version = v.trim()),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: box(bg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(tr('应用 ID 从哪里获取？'), 13, diamond, bold),
                      gap(5),
                      note(
                        tr(
                          '在 Microsoft Entra 管理中心的「应用注册」中选择或注册自己的应用，从「概述」复制应用程序 ID。应用需支持个人微软账户，并在「身份验证」中允许公共客户端流。',
                        ),
                      ),
                      gap(8),
                      note(
                        tr(
                          '普通应用注册不保证能访问 Xbox 和 Minecraft 商城。只使用获准用于本应用的 ID。无需客户端密钥。',
                        ),
                        color: peach,
                      ),
                      gap(7),
                      SelectableText(
                        'https://entra.microsoft.com/',
                        style: font(12, diamond),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          width: 515,
          submit: advanced ? tr('请求登录代码') : tr('用默认浏览器登录'),
          confirm:
              !advanced ||
                  validApplication(id) &&
                      RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,5}(\.\d{1,5})?$')
                          .hasMatch(version)
              ? () => Navigator.pop(ctx, true)
              : null,
        ),
      ),
    );
    if (ok != true || !mounted) return;
    _showShelf(_ShelfTab.library);
    if (!advanced) {
      if (market.loading || !_directLogin) return;
      _openVerification = true;
      await market.login(_releaseId, defaultVersion, remember: autoLogin);
      return;
    }
    try {
      if (remember) {
        atomicWrite(savedApp.path, id.codeUnits);
      } else if (savedApp.existsSync()) {
        atomicWrite(savedApp.path, []);
      }
    } on FileSystemException {
      flash(tr('未能保存应用 ID，本次仍可登录'));
    } on Problem {
      flash(tr('应用 ID 保存路径无效，本次仍可登录'));
    }
    await market.login(id, version, remember: autoLogin);
  }

  Widget cloudStatus() {
    final waiting = market.phase == 'prompt';
    final title = switch (market.phase) {
      'starting' => tr('正在申请登录代码'),
      'prompt' => tr('请在微软官网确认登录'),
      'xbox' => tr('微软已授权，正在连接 Xbox 和基岩版'),
      'inventory' => tr('正在同步库'),
      'renewing' => tr('正在自动登录并续期'),
      'error' => market.failureTitle,
      _ => tr('连接你的微软账户'),
    };
    return LayoutBuilder(
      builder: (context, limits) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (limits.maxHeight - 24).clamp(0.0, double.infinity),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 475),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (limits.maxHeight > 235) ...[
                    sym(
                      waiting
                          ? Icons.devices_rounded
                          : market.error.isNotEmpty
                          ? Icons.warning_amber_rounded
                          : Icons.cloud_outlined,
                      32,
                      market.error.isNotEmpty ? peach : diamond,
                    ),
                    gap(12),
                  ],
                  txt(title, 16, ink, bold),
                  gap(8),
                  if (waiting) ...[
                    SelectableText(
                      market.code,
                      style: font(26, accent, heavy).copyWith(letterSpacing: 4),
                    ),
                    gap(6),
                    note(
                      tr("请在默认浏览器中打开 {0}，核对账号和应用名称后输入上方代码。请勿分享代码。完成后回到方块仓。", [
                        market.verificationAddress,
                      ]),
                    ),
                  ] else if (market.error.isNotEmpty) ...[
                    note(market.error, color: peach),
                    if (market.xboxAdvice.isNotEmpty) ...[
                      gap(7),
                      note(market.xboxAdvice, color: ink),
                    ],
                    if (market.xboxError != null) ...[
                      gap(8),
                      SelectableText(
                        'XErr ${market.xboxError}',
                        style: font(13, muted),
                      ),
                    ],
                  ] else if (market.loading) ...[
                    const SizedBox(
                      width: 220,
                      child: LinearProgressIndicator(
                        color: accent,
                        backgroundColor: tile,
                      ),
                    ),
                    gap(6),
                    note(tr('账户服务正在响应，无需启动游戏。')),
                  ] else
                    note(
                      _directLogin
                          ? tr('用自己的微软账号登录，在「我的库」中查看尚未下载的附加包。')
                          : tr('登录后可在库中查看尚未下载的附加包。首次连接需要应用 ID 和 Xbox 服务权限。'),
                    ),
                  gap(14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (waiting)
                        action(
                          tr('用默认浏览器验证'),
                          Icons.open_in_new,
                          () => accountPage(market.verificationPage),
                          primary: true,
                        ),
                      if (market.xboxFailure)
                        action(
                          tr('打开 Xbox 官网'),
                          Icons.open_in_new,
                          () => accountPage('xbox'),
                        ),
                      if (market.loading) ...[
                        if (!_showSignOut)
                          action(
                            tr('取消登录'),
                            Icons.close_rounded,
                            () => market.logout(forget: false),
                          ),
                      ] else if (market.connected || market.renewable) ...[
                        action(
                          tr('刷新'),
                          Icons.sync,
                          () => refreshShelf(report: true),
                          primary: true,
                        ),
                      ] else ...[
                        if (market.saved || market.failureStage == 'vault')
                          action(
                            tr('清除登录记录'),
                            Icons.logout_rounded,
                            forgetMarket,
                          ),
                        action(
                          market.error.isEmpty
                              ? (_directLogin ? tr('登录微软账号') : tr('配置并登录'))
                              : market.xboxFailure
                              ? tr('重新登录')
                              : tr('检查登录设置'),
                          Icons.login_rounded,
                          configureMarket,
                          primary: true,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Iterable<OfferMatch> _accountMatches([List<Mod>? local]) {
    final index = OfferIndex(
      local ?? groups.list,
      shelf.restorable,
      const <String>{},
      templates: templates,
      scanned: _storeScanned && library.warnings.isEmpty,
    );
    return index.catalog(market);
  }

  Widget cloudBody(
    String q,
    List<OfferMatch> rows,
    Map<OfferMatch, OfferSize?> amounts,
    int updates,
  ) {
    if (!market.hasList) return cloudStatus();
    final filters = [
      for (final f in AccountFilter.values)
        if (f != AccountFilter.updates || updates > 0 || offerFilter == f) f,
    ];
    final notice = market.error.isNotEmpty
        ? tr("当前显示缓存。{0}", [market.error])
        : market.loading
        ? _reportUpdates
              ? tr('正在检查更新…')
              : tr('正在同步库…')
        : _waitingForSizes
        ? tr('正在读取模组容量…')
        : market.notice;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          child: Row(
            children: [
              Flexible(
                flex: 4,
                child: fitLabel(
                  tabs(
                    [
                      for (final f in filters)
                        if (f == AccountFilter.updates && updates > 0)
                          tr("可更新 {0}", [updates])
                        else
                          f.label,
                    ],
                    filters.indexOf(offerFilter),
                    (i) {
                      if (offerFilter == filters[i]) return;
                      top(accountScroll);
                      repaint(() {
                        offerFilter = filters[i];
                        _reportUpdates = false;
                      });
                    },
                  ),
                ),
              ),
              gap(9),
              // 手动检查的结果留在筛选栏，避免在小窗口遮住底部操作按钮。
              if (_reportUpdates && market.phase == 'done' && q.isEmpty)
                Expanded(
                  child: txt(
                    updates > 0 ? tr("发现 {0} 项更新", [updates]) : tr('未发现可用更新'),
                    12,
                    diamond,
                  ),
                )
              else if (offerFilter == AccountFilter.updates ||
                  (offerFilter == AccountFilter.mods && q.isEmpty))
                const Spacer()
              else
                Expanded(child: txt(tr("{0} 项", [rows.length]), 12, muted)),
            ],
          ),
        ),
        if (notice.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(17, 0, 17, 10),
            child: Row(
              children: [
                sym(
                  Icons.info_outline_rounded,
                  15,
                  market.error.isEmpty ? diamond : peach,
                ),
                gap(8),
                Expanded(
                  child: txt(notice, 12, market.error.isEmpty ? muted : peach),
                ),
              ],
            ),
          ),
        const Divider(),
        Expanded(
          child: rows.isEmpty
              ? SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: note(
                      market.offers.isEmpty
                          ? tr('本次服务查询没有返回商品。请确认登录的是正确的微软账户。')
                          : offerFilter == AccountFilter.updates && q.isEmpty
                          ? tr('暂无可用更新。')
                          : offerFilter == AccountFilter.mods && q.isEmpty
                          ? tr('暂无可显示的模组。装扮、礼包和待核对的商品在「其它」中。')
                          : tr('当前筛选下没有匹配的商品。'),
                    ),
                  ),
                )
              : ListView.separated(
                  controller: accountScroll,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (_, i) => offerRow(rows[i], amounts[rows[i]]),
                ),
        ),
      ],
    );
  }

  Widget _offerIcon(OfferMatch match, {required bool hidden}) {
    final offer = match.offer;
    final local = match.groups.firstOrNull ?? match.restorable?.mod;
    if (local != null &&
        (offer.bundle || local.parts.any((pack) => pack.icon != null))) {
      return iconForMod(local, 45);
    }
    final template = match.localTemplate;
    if (template != null) {
      final path = p.join(template.path, 'pack_icon.png');
      if (FileSystemEntity.typeSync(path, followLinks: false) ==
              FileSystemEntityType.file &&
          FileStat.statSync(path).size < 12 * 1024 * 1024) {
        return art(path, 45, world: true);
      }
    }
    final fallback = Container(
      width: 45,
      height: 45,
      decoration: box(tile, border: edge),
      child: sym(
        offer.mod ? Icons.extension_outlined : Icons.inventory_2_outlined,
        22,
        diamond,
      ),
    );
    final scope = market.scope;
    if (scope == null || scope != (layout?.key ?? '0000000000000000')) {
      return fallback;
    }
    final cache = _covers ??= OfferCovers(prefs.home, scope);
    // 只由实际构建的列表行加载。换序或搜索后，旧请求不能串到其它商品。
    return Builder(
      key: ValueKey((scope, offer.id, offer.thumbnail?.hashCode)),
      builder: (row) {
        final future = cache.load(
          offer,
          online:
              showAccount &&
              !hidden &&
              market.phase == 'done' &&
              !market.rateLimited,
          saved: market.saved,
          wanted: () => row.mounted,
        );
        if (future == null) return fallback;
        return FutureBuilder(
          key: ObjectKey(future),
          future: future,
          builder: (context, snapshot) {
            final bytes = snapshot.data;
            if (bytes == null) return fallback;
            return ClipRRect(
              borderRadius: round(9),
              child: Image.memory(
                bytes,
                width: 45,
                height: 45,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
            );
          },
        );
      },
    );
  }

  Widget offerRow(OfferMatch match, OfferSize? amount, {bool hidden = false}) {
    final o = match.offer;
    final first = match.groups.firstOrNull;
    final rest = match.restorable;
    final summary = o.bundle && market.resolvedBundles.contains(o);
    final reason = _blocker(match);
    final title = match.title;
    final showAction =
        !hidden &&
        !summary &&
        rest == null &&
        !market.loading &&
        (!match.complete || match.hasUpdate);
    final version = match.versionLine(cached: market.showingCache);
    final change =
        match.hasUpdate ||
        match.status == CatalogStatus.older ||
        match.status == CatalogStatus.mixed;
    final detailAction = hidden || !match.complete || o.template
        ? null
        : (BuildContext ctx) => action(
            reason != null
                ? tr('下载方式')
                : match.hasUpdate
                ? tr('版本对比')
                : tr('版本与重装'),
            Icons.system_update_alt_rounded,
            () {
              Navigator.pop(ctx);
              _downloadOffer(match);
            },
            wide: true,
          );
    void showItem() => message(
      title,
      [
        tr("商品 ID   {0}", [o.id.isEmpty ? tr("未知") : o.id]),
        if (match.creator.isNotEmpty) tr("作者   {0}", [match.creator]),
        if (!o.bundle && title != o.title && o.title.isNotEmpty)
          tr("商城名称   {0}", [o.title]),
        if (o.bundleNames.isNotEmpty)
          tr("所属礼包   {0}", [o.bundleNames.join("、")]),
        if (summary)
          tr('已单独识别礼包中的模组。可用礼包名搜索对应模组。')
        else if (o.bundle)
          tr('未取得独立商品资料，暂时无法核对更新。'),
        if (o.type.isNotEmpty) tr("商品类型   {0}", [o.type]),
        if (!summary) tr("本机状态   {0}", [match.state.label]),
        if (match.hasImports) tr('在「模组库 → 外部」找到了相同包 ID。导入文件的版本和商城版本可能不同。'),
        if (match.localTemplate != null)
          tr("本机模板目录   {0}", [match.localTemplate!.path]),
        if (o.skinIds.isNotEmpty) tr('附带的皮肤由基岩版管理，不参与模组下载和更新。'),
        if (o.packIds.isNotEmpty) tr("\n模组包 ID\n{0}", [o.packIds.join("\n")]),
        for (final mod in match.groups) ...[
          '\n${mod.name}  ${mod.location}',
          for (final part in mod.parts.resourcesFirst)
            tr("{0}  当前版本 v{1}", [part.kind.label, part.version]),
        ],
        if (match.comparisons.isNotEmpty &&
            (o.versions.isNotEmpty || match.groups.isNotEmpty)) ...[
          tr("\n版本对比{0}", [market.showingCache ? tr("（上次同步）") : ""]),
          for (final pair in match.comparisons.resourcesFirst)
            tr("{0}  本机 {1}  →  商城 {2}", [
              pair.kind?.label ?? pair.id,
              pair.local ?? tr("未匹配"),
              pair.remote ?? tr("未提供"),
            ]),
        ],
        if (!summary && (!match.complete || reason != null) && rest == null)
          '\n${_direct(match) ? tr("可在方块仓下载并校验整套模组。使用权由基岩版核验。") : _deliveryReason(match)}',
      ].join('\n'),
      extraAction: detailAction,
    );
    return Tap(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 13),
        child: Row(
          children: [
            _offerIcon(match, hidden: hidden),
            gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  hint(title, txt(title, 14, ink, bold)),
                  gap(6),
                  Row(
                    children: [
                      Flexible(
                        child: txt(
                          [
                            match.label,
                            if (match.creator.isNotEmpty) match.creator,
                            if (!change && version.isNotEmpty) version,
                          ].join('  '),
                          12,
                          muted,
                        ),
                      ),
                      if (amount != null) ...[
                        gap(9),
                        hint(
                          switch (amount.source) {
                            SizeSource.local => tr('整套模组的本机占用'),
                            SizeSource.removed => tr('回收站中的整套大小'),
                            SizeSource.download => tr('整套下载量（含已缓存文件）'),
                          },
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              sym(
                                switch (amount.source) {
                                  SizeSource.local => Icons.folder_outlined,
                                  SizeSource.removed => Icons.restore_rounded,
                                  SizeSource.download => Icons.download_rounded,
                                },
                                14,
                                diamond,
                              ),
                              gap(3),
                              txt(libraryMB(amount.bytes), 12, diamond, med),
                            ],
                          ),
                        ),
                      ] else if (o.mod || o.template) ...[
                        gap(8),
                        txt(
                          _waitingForSizes &&
                                  o.delivery.available &&
                                  !match.complete
                              ? tr('统计中')
                              : tr('大小未知'),
                          12,
                          dim,
                        ),
                      ],
                    ],
                  ),
                  if (change) ...[
                    gap(4),
                    hint(
                      version,
                      txt(version, 12, match.hasUpdate ? diamond : peach, med),
                    ),
                  ],
                  if (showAction &&
                      reason != null &&
                      !market.showingCache &&
                      (o.mod ||
                          o.template ||
                          first != null ||
                          !o.delivery.available && o.type.isEmpty)) ...[
                    gap(4),
                    hint(reason.detail, txt(reason.label, 12, peach, med)),
                  ],
                ],
              ),
            ),
            gap(9),
            if (hidden)
              square(
                Icons.visibility_rounded,
                tr('取消隐藏'),
                () => toggleHidden(title, match.visibilityIds),
                color: accent,
              )
            else ...[
              if (match.state == MatchState.partial ||
                  match.state == MatchState.overlap) ...[
                badge(match.state.label, peach),
                gap(8),
              ],
              if (match.localTemplate?.canCreate == true) ...[
                square(
                  Icons.folder_outlined,
                  tr('打开模板目录'),
                  () => open(match.localTemplate!.path),
                ),
                gap(6),
                action(
                  tr('用模板创建'),
                  Icons.add_rounded,
                  () => newWorld(fromTemplate: match.localTemplate),
                  primary: true,
                ),
              ] else if (match.localTemplate != null)
                action(
                  tr('打开模板目录'),
                  Icons.folder_outlined,
                  () => open(match.localTemplate!.path),
                  quiet: true,
                )
              else if (rest != null)
                action(
                  tr('一键恢复'),
                  Icons.restore_rounded,
                  () => reinstall(rest),
                  primary: true,
                )
              else if (first != null && match.groups.length == 1)
                action(
                  tr('本机详情'),
                  Icons.folder_outlined,
                  () => details(first, extraAction: detailAction),
                  quiet: true,
                )
              else if (first != null)
                action(
                  tr('详情'),
                  Icons.info_outline_rounded,
                  showItem,
                  quiet: true,
                ),
              if (showAction)
                if (reason == null)
                  action(
                    o.template
                        ? tr('下载模板')
                        : first == null
                        ? tr('下载并安装')
                        : match.hasUpdate
                        ? tr('更新')
                        : tr('核对文件'),
                    first == null
                        ? Icons.download_rounded
                        : Icons.system_update_alt_rounded,
                    () => _downloadOffer(match),
                    primary: true,
                    tip: first == null
                        ? tr('查看预计大小和版本，确认后再下载安装')
                        : tr('先对比各包版本，确认后再下载'),
                  )
                else if ((_linkChecks[o] ?? 0) < 0)
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  action(
                    tr('下载方式'),
                    Icons.download_rounded,
                    () => _downloadOptions(match),
                    tip: tr('查看下载条件和市场商品页'),
                  ),
              if (match.visibilityIds.isNotEmpty)
                pop<String>(
                  [
                    ('info', Icons.info_outline_rounded, tr('详情'), ink),
                    ('hide', Icons.visibility_off_outlined, tr('隐藏模组'), ink),
                  ],
                  (value) {
                    if (value == 'hide') {
                      toggleHidden(title, match.visibilityIds);
                    } else {
                      showItem();
                    }
                  },
                ),
            ],
          ],
        ),
      ),
      showItem,
    );
  }
}
