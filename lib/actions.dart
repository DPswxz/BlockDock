part of 'main.dart';

extension _Actions on _HomeState {
  Future<void> message(
    String title,
    String text, {
    WidgetBuilder? extraAction,
  }) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => sheet(
        ctx,
        title,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText(text, style: font(13, ink).copyWith(height: 1.65)),
            if (extraAction != null) ...[gap(12), extraAction(ctx)],
          ],
        ),
      ),
    );
  }

  Future<bool> ask(
    String title,
    String text,
    String submit, {
    bool danger = false,
  }) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => sheet(
            ctx,
            title,
            note(text, color: ink),
            submit: submit,
            confirm: () => Navigator.pop(ctx, true),
            danger: danger,
          ),
        ) ??
        false;
  }

  Future<bool> discard() async =>
      !dirty ||
      await ask(
        tr('有尚未应用的调整'),
        tr('继续将放弃本次启用、停用和排序调整。已保存的预设不受影响。'),
        tr('放弃调整'),
        danger: true,
      );
  void flash(String message) {
    if (!mounted) return;
    _noticeTimer?.cancel();
    _notice.value = message;
    _noticeTimer = Timer(
      const Duration(milliseconds: 2800),
      () => _notice.value = null,
    );
  }

  // 浮层随窗口宽度居中，不遮住底部操作栏，也不截获列表点击。
  Widget noticeBar() => Positioned(
    left: 12,
    right: 12,
    bottom: 86,
    child: IgnorePointer(
      child: ValueListenableBuilder<String?>(
        valueListenable: _notice,
        builder: (_, message, _) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: message == null
              ? const SizedBox.shrink()
              : Semantics(
                  key: ValueKey(message),
                  liveRegion: true,
                  child: Container(
                    width: 415,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    decoration: box(
                      const Color(0xff35322f),
                      border: const Color(0xff5b5651),
                      radius: 10,
                    ),
                    child: Row(
                      children: [
                        sym(Icons.check_circle_outline_rounded, 18, accent),
                        gap(9),
                        Expanded(child: Text(message, style: font(13, ink))),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    ),
  );

  Future<void> launchGame() async {
    if (busy != null) return;
    try {
      if (widget.openGame()) return;
    } catch (_) {
      // ShellExecuteW 加载失败与系统拒绝启动使用同一条本地化提示。
    }
    await message(tr('打开游戏'), tr('无法启动基岩版，请检查 Minecraft 安装和协议关联。'));
  }

  Future<void> open(String dir) async {
    try {
      if (!Directory(dir).existsSync()) throw Problem(tr("目录不存在。\n{0}", [dir]));
      await Process.start(
        p.join(Platform.environment['SystemRoot']!, 'explorer.exe'),
        [dir],
        mode: ProcessStartMode.detached,
      );
    } catch (e) {
      await message(tr('无法打开文件夹'), e.toString());
    }
  }

  void persist() {
    try {
      prefs.save();
    } catch (e) {
      message(tr('设置未能写入'), e.toString());
    }
  }

  Future<void> refreshWorlds() => work(tr('正在读取世界'), () async {
    await refresh(keep: true, keepFilters: true);
    flash(tr('世界列表已刷新'));
  });

  Future<void> selectWorld(World w) async {
    if (showAccount && w.path == world?.path) {
      closeAccount();
      return;
    }
    if (w.path == world?.path || !await discard()) return;
    await work(tr('正在读取世界'), () async {
      final latest = World.read(w.path);
      final lib = await _compute(_readLib, (layout!, latest));
      repaint(() {
        showAccount = false;
        world = latest;
        library = lib;
        market.localizeInstalled(library, templates);
        _localStamp = null;
        shelf = Shelf.empty;
        measurePacks();
        draft = latest.config.copy();
        resetFilter();
        worlds = [for (final x in worlds) x.path == w.path ? latest : x];
        prefs.account = layout!.account;
        prefs.world = w.path;
      });
      persist();
      if (latest.error != null) await message(tr('无法读取配置'), latest.error!);
    });
  }

  Future<void> switchRoot(Layout choice) async {
    if (!await discard()) return;
    await work(tr('正在切换游戏目录'), () async {
      await refresh(root: choice.account);
      prefs.account = layout!.account;
      prefs.world = world?.path;
      persist();
    });
  }

  Future<void> toggle(Mod mod, {bool remove = false}) async {
    if (!editable) return;
    try {
      final mods = groups;
      if (remove || mod.active(draft)) {
        final next = mods.disable(draft, mod);
        final extras = mods
            .ordered(draft)
            .where((x) => x.key != mod.key && !x.used(next))
            .toList();
        if (extras.isNotEmpty &&
            !await ask(
              tr('同时停用依赖模组'),
              tr("下列模组依赖「{0}」，需要一起停用。\n\n{1}", [
                mod.name,
                extras.map((x) => x.name).join('\n'),
              ]),
              tr('一起停用'),
            )) {
          return;
        }
        repaint(() => draft = next);
      } else {
        await enableMods([mod]);
      }
    } catch (e) {
      await message(tr('无法调整模组'), e.toString());
    }
  }

  Future<void> enableMods(List<Mod> mods) async {
    final next = groups.enable(draft, mods, previous: world!.config);
    final replaced = groups.ordered(draft).where((m) => !m.used(next)).toList();
    if (replaced.isNotEmpty &&
        !await ask(
          tr('切换模组版本'),
          tr("以下版本将被替换，配套包会一起切换。\n\n{0}", [
            replaced.map((m) => '${m.name}   v${m.main.version}').join('\n'),
          ]),
          tr('切换版本'),
        )) {
      return;
    }
    repaint(() {
      draft = next;
      top(orderScroll);
    });
  }

  String names(List<Pack> list) => list.resourcesFirst
      .map((x) => '${x.name}  ${x.kind.label}  v${x.version}')
      .join('\n');
  void hide(Mod mod) =>
      toggleHidden(mod.name, {for (final part in mod.parts) part.id});

  void toggleHidden(String name, Set<String> ids) {
    if (ids.isEmpty) return;
    final linked = _visibility(groups.list).expand(ids);
    final show = linked.any(prefs.hidden.contains);
    repaint(() {
      if (show) {
        prefs.hidden.removeAll(linked);
      } else {
        prefs.hidden.addAll(linked);
      }
    });
    persist();
    flash(show ? tr('已恢复整套显示') : tr("已隐藏「{0}」，启用状态不变。", [name]));
  }

  void assign(Mod mod, String? label) {
    repaint(() {
      if (label == null) {
        prefs.categories.remove(mod.id);
      } else {
        prefs.categories[mod.id] = label;
      }
    });
    persist();
    flash(
      tr("「{0}」已归入{1}", [
        mod.name,
        categoryTitle(mod.category(prefs.categories)),
      ]),
    );
  }

  Future<void> chooseCategory(Mod mod) async {
    final labels = {...categories, ...prefs.categories.values};
    var custom = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => sheet(
        ctx,
        tr('设置分类'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt(mod.name, 14, ink, bold),
            gap(14),
            Wrap(
              spacing: 7,
              runSpacing: 8,
              children: [
                for (final label in labels)
                  Tap(
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: txt(
                        categoryTitle(label),
                        13,
                        label == mod.category(prefs.categories) ? accent : ink,
                      ),
                    ),
                    () => Navigator.pop(ctx, label),
                    fill: label == mod.category(prefs.categories)
                        ? accentPanel
                        : tile,
                  ),
              ],
            ),
            gap(16),
            TextField(
              maxLength: 16,
              style: font(14),
              decoration: InputDecoration(hintText: tr('输入自定义分类')),
              onChanged: (s) => custom = s.trim(),
              onSubmitted: (s) {
                if (s.trim().isNotEmpty) Navigator.pop(ctx, s.trim());
              },
            ),
            action(
              tr('恢复自动分类'),
              Icons.auto_awesome_outlined,
              () => Navigator.pop(ctx, ''),
              quiet: true,
              color: accent,
            ),
          ],
        ),
        submit: tr('使用新分类'),
        confirm: () {
          if (custom.isNotEmpty) Navigator.pop(ctx, custom);
        },
      ),
    );
    if (value != null) assign(mod, value.isEmpty ? null : value);
  }

  Future<void> savePreset() async {
    if (!editable) return;
    final preset = draft.forPreset();
    var name = '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final exists = prefs.presets.containsKey(name);
          void submit() {
            if (name.isNotEmpty) Navigator.pop(ctx, name);
          }

          return sheet(
            ctx,
            tr('保存模组预设'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                note(
                  tr("保存当前 {0} 个模组的版本、子包选项与载入顺序。", [
                    groups.ordered(preset).length,
                  ]),
                ),
                gap(14),
                TextField(
                  autofocus: true,
                  maxLength: 36,
                  style: font(14),
                  decoration: InputDecoration(hintText: tr('例如   生存  农场与家具')),
                  onChanged: (v) => update(() => name = v.trim()),
                  onSubmitted: (_) => submit(),
                ),
                if (exists) note(tr('已有同名预设，保存后将覆盖。'), color: peach),
              ],
            ),
            submit: exists ? tr('覆盖预设') : tr('保存预设'),
            confirm: name.isEmpty ? null : submit,
          );
        },
      ),
    );
    if (value == null) return;
    await storePreset(value, preset);
  }

  Future<void> storePreset(String name, StackSet? value) async {
    final old = prefs.presets[name];
    try {
      if (value == null) {
        prefs.presets.remove(name);
      } else {
        prefs.presets[name] = value;
      }
      prefs.save();
      flash(value == null ? tr('已删除预设') : tr("已保存预设「{0}」", [name]));
    } catch (e) {
      if (old == null) {
        prefs.presets.remove(name);
      } else {
        prefs.presets[name] = old;
      }
      await message(tr('预设更新失败'), e.toString());
    }
    repaint();
  }

  Future<void> presetAction(String action, String name) async {
    if (action == 'delete') {
      if (await ask(
        tr('删除预设'),
        tr("确定删除「{0}」吗？世界和模组文件会保留。", [name]),
        tr('删除预设'),
        danger: true,
      )) {
        await storePreset(name, null);
      }
      return;
    }
    if (!editable) return message(tr('无法载入'), tr('请先选择可用的世界。'));
    if (action == 'update') {
      final preset = draft.forPreset();
      if (await ask(
        tr('覆盖预设'),
        tr("将用当前的 {0} 个模组和载入顺序覆盖「{1}」。", [groups.ordered(preset).length, name]),
        tr('确认覆盖'),
      )) {
        await storePreset(name, preset);
      }
      return;
    }
    await preview(prefs.presets[name]!.forPreset(), name);
  }

  Future<void> preview(StackSet target, String name) async {
    if (!editable || !await discard()) return;
    final issues = library.issues(target, original: world!.config);
    repaint(() {
      showAccount = false;
      draft = target.copy();

      top(orderScroll);
    });
    if (issues.isNotEmpty) {
      await message(
        tr('已载入，部分包不可用'),
        tr("{0}\n\n请安装相应版本或在右侧停用这些条目，再应用到世界。", [issues.join('\n')]),
      );
    } else {
      flash(
        dirty
            ? tr("已载入「{0}」，确认后点「应用到世界」", [name])
            : tr("当前配置已与「{0}」一致", [name]),
      );
    }
  }

  Future<void> applyDraft() async {
    if (!editable || !dirty) return;
    final w = world!;
    final removed = <Pack>[], added = <Pack>[];
    for (final k in Kind.values) {
      for (final r in w.config[k]) {
        if (!draft[k].any((x) => x.id == r.id && x.version == r.version)) {
          removed.add(library.lookup(k, r));
        }
      }
      for (final r in draft[k]) {
        if (!w.config[k].any((x) => x.id == r.id && x.version == r.version)) {
          added.add(library.lookup(k, r));
        }
      }
    }
    final detail = [
      tr("将备份「{0}」的配置，只写入有改动的包列表。", [w.name]),
      if (added.isNotEmpty) tr("启用 {0} 项\n{1}", [added.length, names(added)]),
      if (removed.isNotEmpty)
        tr("停用 {0} 项\n{1}", [removed.length, names(removed)]),
      if (removed.isEmpty && added.isEmpty) tr('仅更改载入顺序或子包选项。'),
      if (removed.any((x) => x.kind == Kind.behavior))
        tr('停用行为包后，进入游戏可能丢失相关方块或物品。建议先用世界横幅右上角的归档按钮备份完整存档。'),
    ].join('\n\n');
    if (!await ask(tr('应用到世界'), detail, tr('确认应用'))) return;
    await work(tr('备份并写入世界配置'), () async {
      final live = await _compute(_readLib, (layout!, w));
      final issues = live.issues(draft, original: w.config);
      if (issues.isNotEmpty) {
        throw Problem(tr("存在不可用的包或依赖：\n{0}", [issues.join('\n')]));
      }
      await _compute(_apply, (prefs, layout!, w, draft));
      await refresh();
      flash(tr('配置已写入，可从「备份与回收站」恢复'));
    });
  }

  Future<List<String>> pick(String type) async {
    try {
      return await _native.invokeListMethod<String>(type) ?? [];
    } catch (e) {
      await message(tr('无法选择文件'), e.toString());
      return [];
    }
  }

  Future<void> chooseFiles() async => addFiles(await pick('files'));
  Future<void> chooseFolderPack() async => addFiles(await pick('folder'));
  Future<void> changeMod(Mod mod) async {
    if (mod.source == Source.market) {
      await openAccount();
      if (!mounted) return;
      if (!inLibrary) _showShelf(_ShelfTab.library);
      if (market.hasList) {
        final match = _accountMatches()
            .where(
              (row) => mod.parts.any(
                (part) =>
                    row.offer.packIds.contains(part.id) ||
                    part.path != null &&
                        row.offer.packIds.contains(
                          p.basename(part.path!).toLowerCase(),
                        ),
              ),
            )
            .firstOrNull;
        repaint(() {
          _accountHidden = mod.hidden(_visibility(groups.list).hidden);
          offerFilter = match?.inOther == true
              ? AccountFilter.other
              : AccountFilter.mods;
          final id = match?.offer.productId ?? '';
          accountSearch.text = id.isNotEmpty ? id : mod.name;
        });
      }
      return;
    }
    await addFiles(await pick('files'), target: mod);
  }

  Future<({List<Pack> packs, bool replaced})?> installChecked(
    List<String> paths, {
    ({AccountOffer offer, CatalogPlan plan})? purchase,
    Mod? target,
  }) async {
    final current = layout!;
    final offer = purchase?.offer;
    final batch = await _compute(_prepareFiles, (
      current,
      paths,
      offer?.packIds,
      target?.parts.map((x) => x.id).toSet(),
    ));
    try {
      if (!mounted) return null;
      if (batch.replacing && dirty) {
        throw Problem(tr('请先应用当前调整，或将调整保存为预设并撤销后再替换文件。'));
      }
      InstallMode? mode;
      if (purchase != null) {
        // 商城操作在下载前已确认。解包后只能执行已批准的计划，或者停止。
        mode = purchase.plan.authorize(batch);
      } else if (batch.replacing) {
        mode = await confirmReplacement(context, batch);
        if (mode == null || !mounted) return null;
      }
      if (layout != current || offer != null && !market.canDownload(offer)) {
        throw Problem(tr('账号、目录或库中记录已变更，已停止安装。'));
      }
      repaint(
        () => busy = batch.replacing ? tr('正在备份旧包并替换文件') : tr('正在安装整套模组'),
      );
      final packs = await _compute(_commitFiles, (batch, prefs, mode));
      return (packs: packs, replaced: batch.replacing);
    } finally {
      await _compute(_cleanFiles, batch);
    }
  }

  Future<void> addFiles(List<String> paths, {Mod? target}) async {
    if (paths.isEmpty) return;
    if (layout == null) return settings();
    await work(tr('检查并安装模组文件'), () async {
      final result = await installChecked(paths, target: target);
      if (result == null || !mounted) return;
      final packs = result.packs;
      await refresh(keep: true);
      showAccount = false;
      final mods = groups.list.where((m) => packs.any(m.contains)).toList();
      resetFilter();
      final report = mods.map((m) => '${m.name}  ${m.type}').join('\n');
      if (result.replaced) {
        await message(
          tr('替换完成'),
          tr("{0}\n\n旧包已移到「备份与回收站」，原有启用顺序已保留。", [report]),
        );
        return;
      }
      if (!editable) {
        await message(tr('安装完成'), report);
        return;
      }
      if (await ask(
        tr("已安装 {0} 个模组", [mods.length]),
        tr("{0}\n\n要在「{1}」中一起启用吗？取消会保留安装文件。", [report, world!.name]),
        tr('整套启用'),
      )) {
        await enableMods(mods);
        flash(tr('已加入载入列表，确认后点「应用到世界」。'));
      }
    });
  }

  Future<void> shareMod(Mod mod) async {
    final target = layout;
    if (target == null || !canShareMod(library, mod)) return;
    await work(tr('正在核对世界副本'), () async {
      final plan = await _compute(_inspectShare, (
        target,
        shareSelection(library, mod),
      ));
      String status(World w) => plan.mod.active(w.config)
          ? tr('已启用')
          : plan.mod.used(w.config)
          ? tr('部分启用')
          : tr('未启用');
      final info = [
        '${plan.mod.name}  ${sizeText(plan.bytes)}',
        plan.mod.parts.resourcesFirst
            .map((x) => '${x.kind.label} v${x.version}')
            .join('  '),
        '',
        tr('以下 {0} 个世界的副本将合并到共享目录。', [plan.worlds.length]),
        for (final w in plan.worlds) '${w.name}  ${status(w)}',
        '',
        if (plan.savedBytes > 0)
          tr('只移除内容完全相同的副本，预计节省 {0}。', [sizeText(plan.savedBytes)]),
        tr('所有世界均可选择启用。各世界原有的启用状态、子包和载入顺序保持不变。'),
        tr('以后单独复制存档时，请一并备份共享模组。'),
      ].join('\n');
      if (!mounted || !await ask(shareLabel(mod), info, tr('确认共享'))) return;
      repaint(() => busy = tr('正在合并到共享目录'));
      final pending = await _compute(_commitShare, (target, plan));
      await refresh(keep: true, keepFilters: true, incremental: true);
      if (pending != null) {
        await message(tr('已转为共享模组'), tr('重复文件未完全清理，请检查暂存目录。\n{0}', [pending]));
      } else {
        flash(tr('「{0}」已共享，可在其他世界启用。', [plan.mod.name]));
      }
    });
  }

  Future<void> removeMod(Mod mod) async {
    if (!mod.canUninstall) return;
    if (dirty) {
      await message(tr('请先处理当前调整'), tr('请先应用或撤销当前编辑，再卸载模组。'));
      return;
    }
    final target = layout!;
    await work(tr('正在检查世界引用'), () async {
      final plan = await _compute(_inspectRemoval, (target, mod));
      final count = plan.changes.length;
      final info = [
        '${mod.name}  ${sizeText(mod.bytes(sizes))}',
        for (final x in mod.parts.resourcesFirst)
          '${x.kind.label}   v${x.version}   ${sizeText(sizes[x.path])}',
        if (plan.worldId != null)
          tr("\n仅移除「{0}」存档内的副本，保留其他世界和共享目录中的文件。", [plan.worldName]),
        ...plan.retained,
        if (count > 0) ...[
          tr("\n将在以下 {0} 个世界中同时停用此模组，并逐个备份启用配置。", [count]),
          ...plan.details,
          tr('\n停用行为包可能导致方块、物品或实体丢失。建议先备份完整存档。'),
        ],
        if (mod.source == Source.market) tr('\n只移走本机商城文件，保留库中的商品。'),
        tr('\n整套文件移至回收站。恢复文件后需要重新启用。'),
      ].join('\n');
      if (!mounted ||
          !await ask(
            tr('删除整套模组'),
            info,
            count == 0 ? tr('移至回收站') : tr("从 {0} 个世界卸载", [count]),
            danger: true,
          )) {
        return;
      }
      await _compute(_remove, (target, prefs, plan));
      await refresh();
      flash(
        tr("「{0}」已移至回收站{1}", [
          mod.name,
          count > 0 ? tr("，已在 {0} 个世界中停用", [count]) : "",
        ]),
      );
    });
  }

  Future<void> fullBackup() async {
    if (world == null) return;
    await work(tr('正在备份完整世界'), () async {
      final file = await _compute(_archive, (prefs, world!));
      if (await ask(
        tr('完整备份已创建'),
        tr("存档文件已保存到\n{0}\n\n包含磁盘上的世界文件和世界内置包。共享模组和商店内容需另行保留。", [file]),
        tr('打开目录'),
      )) {
        await open(p.dirname(file));
      }
    });
  }
}
