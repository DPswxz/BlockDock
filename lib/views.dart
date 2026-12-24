part of 'main.dart';

extension _Views on _HomeState {
  Future<void> selectLanguage() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => sheet(
        ctx,
        tr('界面语言'),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in languageNames.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Tap(
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: txt(
                            entry.value,
                            15,
                            entry.key == appLanguage ? accent : ink,
                            med,
                          ),
                        ),
                        if (entry.key == appLanguage)
                          sym(Icons.check_rounded, 20, accent),
                      ],
                    ),
                  ),
                  () => Navigator.pop(ctx, entry.key),
                  fill: entry.key == appLanguage ? accentPanel : tile,
                ),
              ),
          ],
        ),
        width: 320,
      ),
    );
    if (!mounted || choice == null) return;
    final app = context.findAncestorStateOfType<_BlockDockState>();
    if (app != null && !app.setLanguage(choice)) flash(tr('语言设置未保存'));
  }

  Widget sidebar(bool slim) {
    final w = slim ? 188.0 : 230.0;
    Widget title(String label, Widget button) => Padding(
      padding: const EdgeInsets.only(left: 6, right: 2),
      child: Row(
        children: [
          Expanded(child: fitLabel(txt(label, 13, muted, bold))),
          button,
        ],
      ),
    );
    Widget nav(String label, IconData icon, VoidCallback? handler) => Tap(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        child: Row(
          children: [
            sym(icon, 18, muted),
            gap(11),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: txt(label, 13.5, muted, med),
              ),
            ),
            sym(Icons.chevron_right_rounded, 15, dim),
          ],
        ),
      ),
      handler,
    );
    return Container(
      width: w,
      decoration: const BoxDecoration(
        color: rail,
        border: Border(right: BorderSide(color: edge)),
      ),
      padding: EdgeInsets.fromLTRB(slim ? 11 : 15, 0, slim ? 11 : 15, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 23, 0, 22),
            child: Row(
              children: [
                const CustomPaint(size: Size.square(40), painter: BlockMark()),
                gap(10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        txt(tr('方块仓'), 20, ink, heavy),
                        gap(2),
                        txt(tr('基岩版模组管理器'), 11.5, muted, med),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          gap(14),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                title(
                  tr('世界列表'),
                  square(
                    Icons.add_rounded,
                    tr('离线新建世界'),
                    newWorld,
                    size: 27,
                    iconSize: 19,
                  ),
                ),
                gap(8),
                for (final item in worlds) worldRow(item, slim),
                if (worlds.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5, bottom: 13, left: 6),
                    child: note(
                      layout == null ? tr('未检测到游戏目录') : tr('还没有本地存档'),
                    ),
                  ),
                gap(4),
                Tap(
                  Container(
                    height: 36,
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        sym(Icons.add_rounded, 17, accent),
                        gap(6),
                        txt(tr('新建世界'), 13, accent, bold),
                      ],
                    ),
                  ),
                  newWorld,
                  fill: const Color(0xff392e22),
                  line: const Color(0xff775324),
                ),
                gap(22),
                const Divider(),
                gap(14),
                title(
                  tr('模组预设'),
                  square(
                    Icons.add_rounded,
                    tr('保存当前启用列表和顺序'),
                    editable ? savePreset : null,
                    size: 27,
                    iconSize: 19,
                  ),
                ),
                gap(6),
                for (final entry in prefs.presets.entries)
                  Tap(
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 5, 0, 5),
                      child: Row(
                        children: [
                          sym(Icons.bookmarks_outlined, 17, diamond),
                          gap(9),
                          Expanded(
                            child: hint(
                              tr("载入预设「{0}」", [entry.key]),
                              txt(entry.key, 13, ink, med),
                            ),
                          ),
                          txt('${groups.ordered(entry.value).length}', 12, dim),
                          pop<String>(
                            [
                              (
                                'load',
                                Icons.playlist_add_check_rounded,
                                tr('载入预设'),
                                ink,
                              ),
                              (
                                'update',
                                Icons.save_outlined,
                                tr('用当前配置覆盖'),
                                ink,
                              ),
                              (
                                'delete',
                                Icons.delete_outline_rounded,
                                tr('删除预设'),
                                red,
                              ),
                            ],
                            (v) => presetAction(v, entry.key),
                            label: tr('预设操作'),
                          ),
                        ],
                      ),
                    ),
                    () => presetAction('load', entry.key),
                  ),
                if (prefs.presets.isEmpty)
                  Tap(
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 10,
                      ),
                      child: Column(
                        children: [
                          sym(Icons.bookmarks_outlined, 22, dim),
                          gap(9),
                          txt(tr('还没有预设'), 13, muted, med),
                          gap(5),
                          txt(tr('保存后可跨世界复用'), 11.5, dim),
                          gap(12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              sym(Icons.add_rounded, 15, accent),
                              gap(4),
                              Flexible(
                                child: fitLabel(
                                  txt(tr('保存当前配置'), 12.5, accent, bold),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    editable ? savePreset : null,
                    fill: const Color(0xff232324),
                    line: edge,
                    radius: 12,
                  ),
                gap(14),
              ],
            ),
          ),
          const Divider(),
          gap(8),
          nav(tr('账户与商店'), Icons.account_circle_outlined, openAccount),
          nav(tr('备份与回收站'), Icons.restore_rounded, history),
          nav(tr('游戏目录'), Icons.folder_open_outlined, settings),
          hint(
            tr('界面语言'),
            nav(
              languageNames[appLanguage]!,
              Icons.language_rounded,
              selectLanguage,
            ),
          ),
          gap(9),
          Container(
            padding: const EdgeInsets.only(
              left: 11,
              right: 4,
              top: 5,
              bottom: 5,
            ),
            decoration: box(bg, radius: 9),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: box(
                    layout == null || playing ? peach : accent,
                    radius: 5,
                  ),
                ),
                gap(8),
                Expanded(
                  child: txt(
                    layout == null
                        ? tr('未连接')
                        : playing
                        ? tr('游戏运行中')
                        : tr("{0} · 已连接", [layout!.title]),
                    12,
                    muted,
                    med,
                  ),
                ),
                square(
                  Icons.refresh_rounded,
                  tr('重新扫描游戏文件'),
                  reload,
                  iconSize: 16,
                  size: 27,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget worldRow(World item, bool slim) {
    final chosen = item.path == world?.path;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Tap(
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              art(item.icon, slim ? 32 : 38, world: true),
              gap(10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: font(13, chosen ? accent : ink, bold),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    gap(4),
                    txt(
                      item.error == null
                          ? tr("{0} 个包  ·  {1}/{2}", [
                              item.config.length,
                              item.modified.month,
                              two(item.modified.day),
                            ])
                          : tr('配置异常'),
                      11.5,
                      item.error == null ? muted : red,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        () => selectWorld(item),
        fill: chosen ? const Color(0xff40301f) : Colors.transparent,
        line: chosen ? const Color(0xffa56b2b) : null,
        tip: item.name,
        radius: 11,
      ),
    );
  }

  Widget banner(double h) {
    final w = world;
    return SizedBox(
      height: h,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: round(15),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const RepaintBoundary(child: CustomPaint(painter: Mineshaft())),
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: .62,
                child: Padding(
                  padding: EdgeInsets.only(left: h > 110 ? 25 : 18),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          sym(Icons.public_rounded, 15, accent),
                          gap(7),
                          txt(tr('当前世界'), 12.5, accent, bold),
                          if (dirty) ...[gap(12), badge(tr('待应用'), peach)],
                        ],
                      ),
                      gap(h > 110 ? 7 : 3),
                      hint(
                        w?.name ?? '',
                        Text(
                          w?.name ?? tr('开始管理模组'),
                          style: font(h > 110 ? 26 : 22, ink, heavy).copyWith(
                            shadows: const [
                              Shadow(blurRadius: 6, color: Colors.black54),
                            ],
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                      gap(h > 110 ? 10 : 5),
                      if (w == null)
                        txt(
                          layout == null
                              ? tr('选择游戏目录以连接基岩版')
                              : tr('新建或载入一个本地世界'),
                          13,
                          muted,
                        )
                      else if (w.error != null)
                        Tap(
                          txt(tr('配置读取异常 · 查看原因'), 13, red),
                          () => message(tr('读取失败'), w.error!),
                        )
                      else
                        Row(
                          children: [
                            sym(Icons.extension_outlined, 15, copper),
                            gap(6),
                            txt(
                              tr("{0} 行为包", [draft[Kind.behavior].length]),
                              13,
                            ),
                            gap(17),
                            sym(Icons.layers_outlined, 16, diamond),
                            gap(6),
                            txt(
                              tr("{0} 资源包", [draft[Kind.resource].length]),
                              13,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 13,
              right: 14,
              child: Row(
                children: [
                  if (w != null) ...[
                    square(
                      Icons.folder_open_rounded,
                      tr('打开世界文件夹'),
                      () => open(w.path),
                      fill: const Color(0x91151515),
                      color: ink,
                      size: 32,
                    ),
                    gap(7),
                    square(
                      Icons.archive_outlined,
                      tr('完整备份为 .mcworld'),
                      fullBackup,
                      fill: const Color(0x91151515),
                      color: ink,
                      size: 32,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget libraryPane(bool slim) {
    final list = groups.list;
    final nHidden = list.where((m) => m.hidden(prefs.hidden)).length;
    final q = search.text.toLowerCase().trim();

    final rows = list.where((m) {
      if (m.hidden(prefs.hidden) != hiddenView) return false;
      if (filter == 1 && m.origin != ModOrigin.thirdParty ||
          filter == 2 && m.origin != ModOrigin.marketplace ||
          filter == 3 && !m.used(draft)) {
        return false;
      }
      if (category != null && m.category(prefs.categories) != category) {
        return false;
      }
      return m.matchesSearch(q, prefs.categories);
    }).toList();
    if (largestFirst) {
      rows.sort(
        (a, b) => (b.bytes(sizes) ?? -1).compareTo(a.bytes(sizes) ?? -1),
      );
    }
    final pad = slim ? 11.0 : 16.0;
    final labels = {...categories, ...prefs.categories.values};
    final measured = rows.where((x) => x.bytes(sizes) != null);
    final total = measured.fold<int>(0, (n, m) => n + m.bytes(sizes)!);
    return Container(
      decoration: box(panel, border: edge, radius: 15),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 14, pad, 0),
            child: Row(
              children: [
                Flexible(
                  flex: 8,
                  child: fitLabel(
                    txt(hiddenView ? tr('已隐藏') : tr('模组库'), 17, ink, heavy),
                  ),
                ),
                gap(8),
                count(rows.length),
                if (!slim && rows.isNotEmpty && measured.isNotEmpty) ...[
                  gap(9),
                  Flexible(
                    child: txt(
                      '${measured.length < rows.length ? '≥ ' : ''}${sizeText(total)}',
                      12,
                      muted,
                    ),
                  ),
                ],
                const Spacer(),
                if (library.warnings.isNotEmpty)
                  square(
                    Icons.warning_amber_rounded,
                    tr('扫描提示'),
                    () => message(tr('扫描提示'), library.warnings.join('\n')),
                    color: peach,
                  ),
                action(
                  tr('安装模组'),
                  Icons.add_rounded,
                  chooseFiles,
                  primary: true,
                  tip: tr('多选文件或拖入窗口，配套文件一次安装'),
                ),
                gap(3),
                pop<String>(
                  [
                    ('files', Icons.file_open_outlined, tr('安装模组文件'), ink),
                    (
                      'folder',
                      Icons.create_new_folder_outlined,
                      tr('安装文件夹'),
                      ink,
                    ),
                    ('open', Icons.folder_outlined, tr('打开共享目录'), ink),
                    ('owned', Icons.storefront_outlined, tr('账户与商店'), accent),
                  ],
                  (v) {
                    if (v == 'open') {
                      if (layout != null) {
                        open(layout!.shared);
                      } else {
                        settings();
                      }
                    } else if (v == 'folder') {
                      chooseFolderPack();
                    } else if (v == 'owned') {
                      openAccount();
                    } else {
                      chooseFiles();
                    }
                  },
                  icon: Icons.expand_more_rounded,
                  label: tr('更多安装方式'),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 10),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 37,
                    child: TextField(
                      controller: search,
                      style: font(13),
                      onChanged: (_) {
                        top(libraryScroll);
                        repaint();
                      },
                      decoration: InputDecoration(
                        hintText: slim ? tr('搜索模组') : tr('搜索名称或 UUID'),
                        prefixIcon: sym(Icons.search_rounded, 19, dim),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 36,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 11,
                        ),
                        suffixIcon: search.text.isEmpty
                            ? null
                            : square(Icons.close_rounded, tr('清空搜索'), () {
                                search.clear();
                                repaint();
                              }),
                      ),
                    ),
                  ),
                ),
                gap(8),
                PopupMenuButton<String>(
                  tooltip: tr('按分类筛选'),
                  color: tile,
                  position: PopupMenuPosition.under,
                  shape: RoundedRectangleBorder(borderRadius: round()),
                  onSelected: (value) {
                    top(libraryScroll);
                    repaint(() => category = value.isEmpty ? null : value);
                  },
                  itemBuilder: (_) => [
                    for (final label in ['', ...labels])
                      PopupMenuItem(
                        value: label,
                        height: 36,
                        child: txt(
                          label.isEmpty ? tr('全部分类') : categoryTitle(label),
                          13,
                          (category ?? '') == label ? accent : ink,
                        ),
                      ),
                  ],
                  child: Container(
                    width: slim ? 83 : 111,
                    height: 35,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    decoration: box(category == null ? tile : accentPanel),
                    child: Row(
                      children: [
                        if (!slim) ...[
                          sym(
                            Icons.category_outlined,
                            15,
                            category == null ? muted : accent,
                          ),
                          gap(5),
                        ],
                        Expanded(
                          child: txt(
                            category != null
                                ? categoryTitle(category!)
                                : (slim ? tr('分类') : tr('全部分类')),
                            12,
                            category == null ? muted : accent,
                            med,
                          ),
                        ),
                        sym(Icons.expand_more_rounded, 15, muted),
                      ],
                    ),
                  ),
                ),
                gap(7),
                square(
                  Icons.sort_rounded,
                  largestFirst ? tr('恢复默认排序') : tr('按占用空间从大到小'),
                  () {
                    top(libraryScroll);
                    repaint(() => largestFirst = !largestFirst);
                  },
                  size: 34,
                  fill: largestFirst ? accentPanel : tile,
                  color: largestFirst ? accent : muted,
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, 11),
            child: Row(
              children: [
                Expanded(
                  child: tabs(
                    [
                      tr('全部'),
                      ...ModOrigin.values.map((v) => v.label),
                      tr('已启用'),
                    ],
                    filter,
                    (i) {
                      top(libraryScroll);
                      repaint(() => filter = i);
                    },
                    expand: true,
                  ),
                ),
                gap(7),
                Tap(
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        sym(
                          hiddenView
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_outlined,
                          16,
                          hiddenView ? accent : muted,
                        ),
                        gap(4),
                        txt(
                          hiddenView
                              ? tr('返回')
                              : slim
                              ? '$nHidden'
                              : tr("已隐藏 {0}", [nHidden]),
                          12,
                          hiddenView ? accent : muted,
                          med,
                        ),
                      ],
                    ),
                  ),
                  () {
                    final next = !hiddenView;
                    resetFilter();
                    repaint(() => hiddenView = next);
                  },
                  tip: hiddenView ? tr('返回模组库') : tr('查看已隐藏的模组'),
                  fill: hiddenView ? accentPanel : Colors.transparent,
                ),
              ],
            ),
          ),
          if (filter == 2)
            Container(
              padding: EdgeInsets.fromLTRB(pad, 4, pad, 4),
              color: accentPanel.withValues(alpha: .55),
              child: Row(
                children: [
                  Expanded(child: note(tr('按商城目录分组，含免费和订阅内容。'), color: muted)),
                  action(
                    tr('查看我的库'),
                    Icons.account_circle_outlined,
                    openAccount,
                    quiet: true,
                    color: accent,
                    height: 30,
                    tip: tr('查看库和本机模组'),
                  ),
                ],
              ),
            ),
          const Divider(),
          Expanded(
            child: rows.isEmpty
                ? empty(
                    Icons.inventory_2_outlined,
                    hiddenView ? tr('没有符合条件的隐藏模组') : tr('暂无匹配的模组'),
                    hiddenView
                        ? tr('隐藏不影响世界中的启用状态。')
                        : filter == 2
                        ? tr('本机暂无匹配的商城包。可在「账户与商店 → 库」查看未下载的模组。')
                        : tr('试试其他分类，或拖入模组安装包。'),
                  )
                : ListView.separated(
                    controller: libraryScroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(
                      indent: 10,
                      endIndent: 10,
                      color: Color(0xff353536),
                    ),
                    itemBuilder: (_, i) => modRow(rows[i], slim),
                  ),
          ),
          const Divider(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad, vertical: 10),
            child: Row(
              children: [
                sym(Icons.file_download_outlined, 16, dim),
                gap(7),
                Expanded(
                  child: txt(
                    tr('拖入 .mcaddon / .mcpack / .zip 安装整套模组'),
                    12,
                    muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget iconForMod(Mod mod, double size) => iconFor(
    mod.parts.where((x) => x.icon != null).firstOrNull ?? mod.main,
    size,
  );
  String spaceOf(Pack x) => x.path != null && !sizes.containsKey(x.path)
      ? '…'
      : sizeText(sizes[x.path]);
  Widget modRow(Mod mod, bool slim, {bool account = false}) {
    final enabled = mod.active(draft);
    final partial = !enabled && mod.used(draft);
    final fg = enabled
        ? accent
        : partial
        ? peach
        : muted;
    final info = categoryTitle(mod.category(prefs.categories));
    final label = enabled
        ? tr('已启用')
        : partial
        ? tr('补齐')
        : tr('启用');
    return Tap(
      Padding(
        padding: EdgeInsets.fromLTRB(slim ? 5 : 9, 11, 3, 11),
        child: Row(
          children: [
            iconForMod(mod, slim ? 39 : 49),
            gap(slim ? 9 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  hint(mod.name, txt(mod.name, 13.5, ink, bold)),
                  gap(4),
                  Row(
                    children: [
                      badge(
                        mod.badgeLabel,
                        mod.source == Source.market
                            ? peach
                            : mod.source == Source.unknown
                            ? red
                            : accent,
                      ),
                      gap(6),
                      Flexible(
                        child: Tap(
                          txt(info, 11.5, muted),
                          () => chooseCategory(mod),
                          tip: tr('设置分类'),
                        ),
                      ),
                      gap(7),
                      Flexible(child: txt('v${mod.main.version}', 11.5, dim)),
                    ],
                  ),
                  gap(4),
                  hint(
                    mod.parts
                        .map((p) => '${p.kind.label}   ${spaceOf(p)}')
                        .join('\n'),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final x in mod.parts) ...[
                            if (x != mod.main) gap(13),
                            sym(
                              x.kind == Kind.behavior
                                  ? Icons.extension_outlined
                                  : Icons.layers_outlined,
                              13,
                              x.kind == Kind.behavior ? copper : diamond,
                            ),
                            gap(4),
                            txt(
                              '${slim ? (x.kind == Kind.behavior ? tr('行为') : tr('资源')) : x.kind.label} ${spaceOf(x)}',
                              11.5,
                              x.kind == Kind.behavior ? copper : diamond,
                              med,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            gap(6),
            if (account) ...[
              txt(sizeText(mod.bytes(sizes)), 13, diamond, med),
              gap(16),
              if (mod.canUninstall)
                square(
                  Icons.delete_outline_rounded,
                  tr('移入回收站'),
                  () => removeMod(mod),
                ),
              gap(9),
            ],
            if (hiddenView && !account)
              square(
                Icons.visibility_rounded,
                tr('取消隐藏'),
                () => hide(mod),
                color: accent,
              )
            else
              Tap(
                Container(
                  height: 31,
                  padding: EdgeInsets.symmetric(horizontal: slim ? 7 : 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      sym(
                        enabled ? Icons.check_rounded : Icons.add_rounded,
                        15,
                        fg,
                      ),
                      if (!slim) ...[gap(4), txt(label, 12, fg, bold)],
                    ],
                  ),
                ),
                editable ? () => toggle(mod) : null,
                fill: enabled ? accentPanel : tile,
                tip: enabled
                    ? tr('整套停用')
                    : partial
                    ? tr('补齐配套包')
                    : tr('整套启用'),
                radius: 7,
              ),
            gap(3),
            pop<String>(
              [
                ('info', Icons.info_outline_rounded, tr('详情与子包'), ink),
                if (mod.canRemove)
                  (
                    'replace',
                    Icons.system_update_alt_rounded,
                    mod.source == Source.market ? tr('在库中查看') : tr('更新或覆盖安装'),
                    diamond,
                  ),
                ('category', Icons.sell_outlined, tr('设置分类'), ink),
                (
                  'hide',
                  hiddenView && !account
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  hiddenView && !account ? tr('取消隐藏') : tr('隐藏模组'),
                  ink,
                ),
                for (final p in mod.parts)
                  if (p.path != null)
                    (
                      p.kind.code,
                      Icons.folder_open_outlined,
                      tr("打开{0}目录", [p.kind.label]),
                      ink,
                    ),
                if (mod.canUninstall)
                  ('remove', Icons.delete_outline_rounded, tr('删除整套模组'), red),
              ],
              (v) {
                switch (v) {
                  case 'info':
                    details(mod);
                  case 'replace':
                    changeMod(mod);
                  case 'category':
                    chooseCategory(mod);
                  case 'hide':
                    hide(mod);
                  case 'remove':
                    removeMod(mod);
                  default:
                    open(mod.parts.firstWhere((x) => x.kind.code == v).path!);
                }
              },
            ),
          ],
        ),
      ),
      () => details(mod),
    );
  }

  Widget orderPane(bool slim) {
    final mods = groups;
    final full = mods.ordered(draft);
    final visible = full.where((m) => !m.hidden(prefs.hidden)).toList();
    final missing = full.length - visible.length;
    final pad = slim ? 11.0 : 16.0;
    final diverged = mods.diverged(draft);
    void move(int from, int dest) {
      repaint(() => mods.reorder(draft, from, dest, prefs.hidden));
    }

    Widget usage(Kind k) {
      final packs = draft[k].map((ref) => library.lookup(k, ref));
      final known = packs.where((p) => sizes[p.path] != null);
      final n = known.fold<int>(0, (s, p) => s + sizes[p.path]!);
      final color = k == Kind.behavior ? copper : diamond;
      return Expanded(
        child: Container(
          decoration: box(color.withValues(alpha: .075), radius: 9),
          padding: EdgeInsets.symmetric(horizontal: slim ? 8 : 11, vertical: 9),
          child: Row(
            children: [
              sym(
                k == Kind.behavior
                    ? Icons.extension_outlined
                    : Icons.layers_outlined,
                15,
                color,
              ),
              gap(6),
              Flexible(
                flex: 2,
                child: fitLabel(
                  txt(
                    slim ? (k == Kind.behavior ? tr('行为') : tr('资源')) : k.label,
                    12,
                    color,
                    med,
                  ),
                ),
              ),
              gap(6),
              Expanded(
                child: FittedBox(
                  alignment: Alignment.centerRight,
                  fit: BoxFit.scaleDown,
                  child: txt(
                    packs.isNotEmpty && known.isEmpty
                        ? (sizes.isEmpty ? '…' : tr('未知'))
                        : '${known.length < packs.length ? '≥ ' : ''}${sizeText(n)}',
                    13,
                    ink,
                    bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: box(panel, border: edge, radius: 15),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 14, pad, 0),
            child: Row(
              children: [
                Flexible(
                  flex: 8,
                  child: fitLabel(txt(tr('载入顺序'), 17, ink, heavy)),
                ),
                gap(8),
                count(full.length),
                const Spacer(),
                action(
                  tr('存为预设'),
                  Icons.bookmark_add_outlined,
                  editable ? savePreset : null,
                  height: 36,
                  quiet: true,
                  color: accent,
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 10),
            child: Row(
              children: [usage(Kind.behavior), gap(8), usage(Kind.resource)],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                sym(Icons.swap_vert_rounded, 15, dim),
                gap(5),
                Expanded(child: txt(tr('拖动整套排序，顶部优先'), 12, muted)),
                if (missing > 0)
                  Tap(txt(tr("隐藏 {0} 项", [missing]), 12, peach), () {
                    resetFilter();
                    repaint(() => hiddenView = true);
                  })
                else
                  hint(
                    tr('行为包和资源包会一起启用、停用和排序'),
                    Row(
                      children: [
                        sym(Icons.link_rounded, 16, accent),
                        gap(4),
                        txt(tr('双包联动'), 12, accent, med),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          gap(11),
          if (diverged)
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 9),
              child: Container(
                decoration: box(const Color(0xff3c3021), radius: 8),
                padding: const EdgeInsets.only(left: 10, right: 3),
                child: Row(
                  children: [
                    Expanded(child: txt(tr('原有两列顺序不同'), 12, peach)),
                    action(
                      tr('一键对齐'),
                      Icons.sync_rounded,
                      () => repaint(() => mods.project(draft, full)),
                      color: peach,
                      quiet: true,
                      height: 33,
                      tip: tr('按当前展示的顺序对齐两类包，应用后生效'),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: visible.isEmpty
                ? empty(
                    Icons.layers_outlined,
                    editable ? tr('暂无可见模组') : tr('请选择世界'),
                    missing > 0
                        ? tr('隐藏模组仍按原顺序生效。')
                        : tr('从模组库启用后，可在此调整整套模组的顺序。'),
                  )
                : ReorderableListView.builder(
                    scrollController: orderScroll,
                    padding: EdgeInsets.symmetric(horizontal: pad - 3),
                    itemCount: visible.length,
                    buildDefaultDragHandles: false,
                    onReorderItem: move,
                    proxyDecorator: (child, index, animation) => Material(
                      color: Colors.transparent,
                      elevation: 9,
                      borderRadius: round(),
                      child: child,
                    ),
                    itemBuilder: (_, i) {
                      final m = visible[i];
                      final size = m.bytes(sizes);
                      final subtitle =
                          '${m.active(draft) ? m.type : tr('配套未启用')} · ${m.badgeLabel} · ${size == null && sizes.isEmpty ? '…' : sizeText(size)}';
                      return Padding(
                        key: ValueKey(m.key),
                        padding: const EdgeInsets.only(bottom: 7),
                        child: Container(
                          height: 62,
                          decoration: box(tile, radius: 10),
                          child: Row(
                            children: [
                              ReorderableDragStartListener(
                                index: i,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: Container(
                                    alignment: Alignment.center,
                                    width: slim ? 23 : 30,
                                    height: 60,
                                    child: sym(
                                      Icons.drag_indicator_rounded,
                                      17,
                                      dim,
                                    ),
                                  ),
                                ),
                              ),
                              if (!slim) ...[
                                SizedBox(
                                  width: 22,
                                  child: txt(
                                    two(full.indexOf(m) + 1),
                                    12,
                                    i == 0 ? accent : muted,
                                    bold,
                                  ),
                                ),
                                gap(3),
                              ],
                              iconForMod(m, slim ? 30 : 37),
                              gap(slim ? 7 : 10),
                              Expanded(
                                child: Tap(
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        hint(
                                          m.name,
                                          txt(m.name, 13, ink, bold),
                                        ),
                                        gap(5),
                                        hint(
                                          m.parts
                                              .map(
                                                (x) =>
                                                    '${x.kind.label} · ${spaceOf(x)}',
                                              )
                                              .join('\n'),
                                          txt(
                                            subtitle,
                                            11.5,
                                            m.active(draft) &&
                                                    m.source != Source.unknown
                                                ? muted
                                                : peach,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  () => details(m),
                                ),
                              ),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  square(
                                    Icons.keyboard_arrow_up_rounded,
                                    tr('上移'),
                                    i == 0 ? null : () => move(i, i - 1),
                                    size: 22,
                                    iconSize: 18,
                                  ),
                                  square(
                                    Icons.keyboard_arrow_down_rounded,
                                    tr('下移'),
                                    i == visible.length - 1
                                        ? null
                                        : () => move(i, i + 1),
                                    size: 22,
                                    iconSize: 18,
                                  ),
                                ],
                              ),
                              gap(3),
                              square(
                                Icons.close_rounded,
                                tr('整套停用'),
                                () => toggle(m, remove: true),
                                size: 26,
                                iconSize: 16,
                              ),
                              gap(5),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          const Divider(),
          Padding(
            padding: EdgeInsets.all(pad - 1),
            child: Row(
              children: [
                if (dirty)
                  action(
                    tr('撤销'),
                    Icons.undo_rounded,
                    () => repaint(() => draft = world!.config.copy()),
                    quiet: true,
                    tip: tr('撤销全部未应用的调整'),
                  )
                else
                  Row(
                    children: [
                      sym(
                        playing
                            ? Icons.lock_outline
                            : Icons.check_circle_outline_rounded,
                        15,
                        playing ? peach : accent,
                      ),
                      gap(6),
                      txt(
                        playing
                            ? tr('游戏运行中')
                            : editable
                            ? tr('已同步')
                            : tr('未选择'),
                        12,
                        muted,
                      ),
                    ],
                  ),
                gap(10),
                Expanded(
                  child: action(
                    tr('应用到世界'),
                    Icons.check_rounded,
                    dirty && editable ? applyDraft : null,
                    primary: true,
                    wide: true,
                    height: 39,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
