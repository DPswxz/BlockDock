part of 'main.dart';

extension _Dialogs on _HomeState {
  Future<void> settings() async {
    final selected = await showDialog<Object>(
      context: context,
      builder: (ctx) => sheet(
        ctx,
        tr('游戏目录'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (choices.isEmpty)
              note(tr('未检测到本地账号。选择账号下的 com.mojang 或 minecraftWorlds 文件夹。')),
            for (final item in choices)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Tap(
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        sym(
                          item.account == layout?.account
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          19,
                          item.account == layout?.account ? accent : dim,
                        ),
                        gap(12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              txt(
                                tr("{0}  ·  {1} 个世界", [
                                  item.title,
                                  item.listWorlds().length,
                                ]),
                                14,
                                ink,
                                bold,
                              ),
                              gap(6),
                              Text(item.account, style: font(12, muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  () => Navigator.pop(ctx, item),
                  fill: tile,
                ),
              ),
            if (layout != null) ...[
              gap(9),
              txt(tr('共享模组目录'), 13, ink, bold),
              gap(6),
              SelectableText(layout!.shared, style: font(12.5, muted)),
            ],
            gap(18),
            action(
              tr('选择其他目录'),
              Icons.folder_open_rounded,
              () => Navigator.pop(ctx, 'browse'),
              wide: true,
            ),
            gap(10),
            action(tr('打开管理器数据目录'), Icons.settings_backup_restore_rounded, () {
              Directory(prefs.home).createSync(recursive: true);
              open(prefs.home);
            }, wide: true),
            gap(13),
            note(tr('新版基岩版请选数字账号目录下的 com.mojang。管理器会自动关联 Shared 中的模组。')),
          ],
        ),
        width: 500,
      ),
    );
    if (selected is Layout && selected.account != layout?.account) {
      await switchRoot(selected);
    }
    if (selected == 'browse') {
      final paths = await pick('folder');
      if (paths.isEmpty) return;
      try {
        await switchRoot(Layout.custom(paths.first));
      } catch (e) {
        await message(tr('目录选择失败'), e.toString());
      }
    }
  }

  Future<void> history() async {
    if (layout == null) return settings();
    try {
      final backups = world == null
          ? <Directory>[]
          : prefs.backups(layout!, world!);
      final trash = TrashItem.list(layout!, prefs);
      final archiveDir = p.join(prefs.home, 'worlds');
      if (!mounted) return;
      var tab = 0;
      final choice = await showDialog<Object>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) {
            Widget item(
              String title,
              String subtitle,
              VoidCallback go, {
              TrashItem? entry,
            }) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                decoration: box(tile),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          txt(title, 13, ink, bold),
                          gap(4),
                          txt(subtitle, 12, muted),
                        ],
                      ),
                    ),
                    action(
                      tab == 0 ? tr('载入') : tr('恢复'),
                      Icons.restore_rounded,
                      go,
                      quiet: true,
                      color: accent,
                    ),
                    if (entry != null)
                      square(
                        Icons.delete_forever_outlined,
                        tr('永久删除整套文件'),
                        () => Navigator.pop(ctx, (purge: entry)),
                        color: red,
                      ),
                  ],
                ),
              ),
            );
            return sheet(
              ctx,
              tr('备份与回收站'),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  tabs(
                    [
                      tr("配置备份  {0}", [backups.length]),
                      tr("回收站  {0}", [trash.length]),
                      tr('完整存档'),
                    ],
                    tab,
                    (v) => update(() => tab = v),
                    expand: true,
                  ),
                  gap(14),
                  if (tab == 0) ...[
                    note(
                      tr("当前世界 · {0}\n写入前自动备份两个包列表。载入后需点「应用到世界」。", [
                        world?.name ?? tr('未选择'),
                      ]),
                    ),
                    gap(13),
                    if (backups.isEmpty)
                      empty(
                        Icons.history_rounded,
                        tr('还没有配置备份'),
                        tr('第一次修改世界的包列表后会显示在这里。'),
                      ),
                    for (final d in backups)
                      item(
                        stamp(
                          File(p.join(d.path, 'before.json'))
                              .lastModifiedSync(),
                        ),
                        tr("{0} · 启用列表与顺序", [world!.name]),
                        () => Navigator.pop(ctx, d),
                      ),
                  ] else if (tab == 1) ...[
                    if (trash.isEmpty)
                      empty(
                        Icons.delete_outline_rounded,
                        tr('回收站是空的'),
                        tr('可在此恢复整套模组。'),
                      ),
                    if (trash.isNotEmpty) ...[
                      note(tr('回收站仍占用磁盘空间。右侧垃圾桶可永久清除整套文件。')),
                      gap(10),
                    ],
                    for (final t in trash)
                      item(
                        t.mod.name,
                        '${t.mod.type} · ${t.mod.source.label}${t.worldId == null ? "" : " · ${t.worldId}"} · v${t.pack.version}',
                        () => Navigator.pop(ctx, t),
                        entry: t,
                      ),
                  ] else ...[
                    note(
                      tr(
                        '将当前世界的磁盘文件打包成 .mcworld。进入游戏前保留一份完整存档，便于在停用行为包后找回原有方块、物品和进度。',
                      ),
                    ),
                    gap(13),
                    action(
                      tr('备份当前世界'),
                      Icons.archive_outlined,
                      world == null ? null : () => Navigator.pop(ctx, 'backup'),
                      primary: true,
                      wide: true,
                    ),
                    gap(10),
                    action(tr('打开完整备份目录'), Icons.folder_outlined, () {
                      Directory(archiveDir).createSync(recursive: true);
                      open(archiveDir);
                    }, wide: true),
                  ],
                ],
              ),
              width: 500,
            );
          },
        ),
      );
      if (choice is Directory) {
        await preview(
          StackSet.parse(readObject(p.join(choice.path, 'before.json'))),
          tr('配置备份'),
        );
      }
      if (choice case (purge: final TrashItem t)) {
        if (await ask(
          tr('永久删除整套文件'),
          tr("将从回收站彻底删除「{0}」的 {1} 个包。此操作不可撤销。", [t.mod.name, t.parts.length]),
          tr('永久删除'),
          danger: true,
        )) {
          await work(tr('清理回收站文件'), () async {
            await _compute(_purge, (layout!, prefs, t));
            flash(tr("已清理「{0}」的文件", [t.mod.name]));
          });
        }
      }
      if (choice is TrashItem) {
        await work(tr('恢复整套模组'), () async {
          await _compute(_restore, (layout!, prefs, choice));
          await refresh(keep: true);
          flash(tr("已恢复 {0}", [choice.mod.name]));
        });
      }
      if (choice == 'backup') await fullBackup();
    } catch (e) {
      await message(tr('无法读取备份'), e.toString());
    }
  }

  Future<void> details(Mod mod, {WidgetBuilder? extraAction}) async {
    final x =
        mod.parts.where((p) => p.subpacks.isNotEmpty).firstOrNull ?? mod.main;
    final active = draft.find(x.kind, x.id);
    final enabled = active != null && x.matches(active);
    var sub = enabled ? active.sub : null;
    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => sheet(
          ctx,
          tr('模组详情'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  iconFor(x, 54),
                  gap(13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(mod.name, style: font(15, ink, bold)),
                        gap(6),
                        txt(
                          '${categoryTitle(mod.category(prefs.categories))}  ·  ${mod.location}  ·  ${sizeText(mod.bytes(sizes))}',
                          12,
                          muted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              gap(16),
              if (x.description.isNotEmpty &&
                  x.description != 'pack.description') ...[
                note(x.description),
                gap(12),
              ],
              for (final part in mod.parts.resourcesFirst)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: box(tile),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          badge(
                            part.kind.label,
                            part.kind == Kind.behavior ? copper : diamond,
                          ),
                          gap(8),
                          txt('v${part.version}', 12, muted),
                          const Spacer(),
                          txt(sizeText(sizes[part.path]), 13, ink, bold),
                          if (part.path != null) ...[
                            gap(6),
                            square(
                              Icons.folder_open_rounded,
                              tr("打开{0}目录", [part.kind.label]),
                              () => open(part.path!),
                            ),
                          ],
                        ],
                      ),
                      gap(5),
                      SelectableText(part.id, style: font(11.5, muted)),
                    ],
                  ),
                ),
              gap(14),
              if (x.dependencies.keys.any(
                (d) => !mod.parts.any((p) => p.id == d),
              )) ...[
                txt(tr('依赖包'), 13, ink, bold),
                gap(6),
                for (final entry in x.dependencies.entries)
                  if (!mod.parts.any((p) => p.id == entry.key))
                    note(
                      '${library.names[entry.key] ?? entry.key}  ·  v${entry.value}',
                    ),
                gap(10),
              ],
              if (x.subpacks.isNotEmpty) ...[
                txt(enabled ? tr('子包选项') : tr('启用后可调整子包'), 13, ink, bold),
                gap(9),
                for (final entry in <String?, String>{
                  null: tr('游戏默认'),
                  ...x.subpacks,
                  if (sub != null && !x.subpacks.containsKey(sub)) sub: sub!,
                }.entries)
                  Tap(
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          sym(
                            sub == entry.key
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            17,
                            enabled ? accent : dim,
                          ),
                          gap(8),
                          Expanded(
                            child: txt(entry.value, 13, enabled ? ink : muted),
                          ),
                        ],
                      ),
                    ),
                    enabled ? () => update(() => sub = entry.key) : null,
                  ),
                gap(10),
              ],
              if (mod.source == Source.world)
                note(
                  tr("这套文件保存在「{0}」中。启用、停用和删除仅影响这个世界的副本。", [
                    world?.name ?? tr("当前世界"),
                  ]),
                )
              else if (mod.origin == ModOrigin.thirdParty)
                note(tr("这套文件位于{0}目录，可在「模组库 → 外部」找到。", [mod.source.label])),
              if (x.source == Source.market)
                note(tr('文件来自商城目录，可能包含免费或订阅内容。购买状态以游戏内为准。')),
              if (x.source == Source.template) note(tr('模板附带的文件仅在此世界使用。')),
              if (x.source == Source.unknown)
                note(tr('未找到对应文件。管理器会保留原有引用，除非你主动停用或替换。'), color: peach),
              if (canShareMod(library, mod)) ...[
                gap(8),
                action(shareLabel(mod), Icons.drive_file_move_outlined, () {
                  Navigator.pop(ctx);
                  shareMod(mod);
                }, wide: true),
              ],
              if (extraAction != null) ...[gap(8), extraAction(ctx)],
              gap(8),
              action(tr('设置分类'), Icons.sell_outlined, () {
                Navigator.pop(ctx);
                chooseCategory(mod);
              }, wide: true),
            ],
          ),
          submit: enabled && x.subpacks.isNotEmpty ? tr('确定') : null,
          confirm: () => Navigator.pop(ctx, true),
        ),
      ),
    );
    if (changed == true && enabled) {
      repaint(() {
        draft[x.kind][draft[x.kind].indexOf(active)] = active.withSub(sub);
      });
    }
  }

  Future<void> newWorld() async {
    if (layout == null) return settings();
    if (!await discard() || !mounted) return;
    var name = '',
        seed = '',
        mode = 0,
        difficulty = 2,
        terrain = 0,
        coords = true;
    String? preset, error;
    final config = await showDialog<NewWorld>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void submit() {
            final number = seed.isEmpty
                ? NewWorld.randomSeed()
                : int.tryParse(seed, radix: 10);
            if (name.isEmpty) {
              update(() => error = tr('请填写世界名称'));
              return;
            }
            if (worlds.any((w) => w.name == name)) {
              update(() => error = tr('该名称已存在，请换一个名称'));
              return;
            }
            if (number == null) {
              update(() => error = tr('种子需为 64 位整数，也可以留空'));
              return;
            }
            Navigator.pop(
              ctx,
              NewWorld(
                name: name,
                seed: number,
                difficulty: difficulty,
                creative: mode == 1,
                flat: terrain == 1,
                coordinates: coords,
                packs: preset == null
                    ? StackSet()
                    : prefs.presets[preset]!.copy(),
              ),
            );
          }

          return sheet(
            ctx,
            tr('新建世界'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field(
                  tr('世界名称'),
                  TextField(
                    autofocus: true,
                    maxLength: 64,
                    style: font(14),
                    decoration: InputDecoration(
                      hintText: tr('给新世界起个名字'),
                      counterText: '',
                    ),
                    onChanged: (v) => name = v.trim(),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: field(
                        tr('游戏模式'),
                        tabs(
                          [tr('生存'), tr('创造')],
                          mode,
                          (v) => update(() => mode = v),
                          expand: true,
                        ),
                      ),
                    ),
                    gap(14),
                    Expanded(
                      child: field(
                        tr('地形'),
                        tabs(
                          [tr('无限'), tr('平坦')],
                          terrain,
                          (v) => update(() => terrain = v),
                          expand: true,
                        ),
                      ),
                    ),
                  ],
                ),
                field(
                  tr('难度'),
                  tabs(
                    [tr('和平'), tr('简单'), tr('普通'), tr('困难')],
                    difficulty,
                    (v) => update(() => difficulty = v),
                    expand: true,
                  ),
                ),
                field(
                  tr('世界种子'),
                  TextField(
                    style: font(14),
                    decoration: InputDecoration(hintText: tr('留空随机，支持负数')),
                    onChanged: (v) => seed = v.trim(),
                  ),
                ),
                if (prefs.presets.isNotEmpty)
                  field(
                    tr('模组预设'),
                    DropdownButtonFormField<String>(
                      initialValue: preset,
                      hint: txt(tr('不使用预设')),
                      isExpanded: true,
                      dropdownColor: tile,
                      items: [
                        DropdownMenuItem(value: null, child: txt(tr('不使用预设'))),
                        for (final key in prefs.presets.keys)
                          DropdownMenuItem(value: key, child: txt(key)),
                      ],
                      onChanged: (v) => update(() => preset = v),
                    ),
                  ),
                Tap(
                  Row(
                    children: [
                      sym(
                        coords
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        19,
                        accent,
                      ),
                      gap(8),
                      txt(tr('显示坐标'), 13),
                    ],
                  ),
                  () => update(() => coords = !coords),
                ),
                gap(13),
                note(
                  tr("离线创建为实验功能。将新建独立存档，首次进入由游戏生成地形。预设仅可使用已安装的共享包和开发包。{0}", [
                    mode == 1 ? tr('创造模式将开启作弊。') : '',
                  ]),
                ),
                if (error != null) note(error!, color: red),
              ],
            ),
            submit: tr('创建世界'),
            confirm: submit,
            width: 490,
          );
        },
      ),
    );
    if (config == null) return;
    var toCreate = config;
    if (config.packs.length > 0) {
      final local = await _compute(_localLibrary, layout!);
      final available = local.availableSubset(config.packs);
      if (available.length != config.packs.length) {
        final skipped = <Pack>[
          for (final k in Kind.values)
            for (final ref in config.packs[k])
              if (available.find(k, ref.id) == null) library.lookup(k, ref),
        ];
        if (!await ask(
          tr('部分预设内容无法带入新世界'),
          tr(
            "商店内容、世界专属包和缺少依赖的包不能直接带入。原预设会保留。\n\n将跳过以下包\n{0}\n\n继续创建将启用 {1} 个可用包。",
            [names(skipped), available.length],
          ),
          available.length == 0 ? tr('创建空白世界') : tr('用可用包创建'),
        )) {
          return;
        }
        toCreate = NewWorld(
          name: config.name,
          seed: config.seed,
          packs: available,
          flat: config.flat,
          coordinates: config.coordinates,
          creative: config.creative,
          difficulty: config.difficulty,
        );
      }
    }
    await work(tr('正在创建世界文件'), () async {
      final path = await _compute(_create, (layout!, toCreate));
      showAccount = false;
      await refresh(selected: path);
      prefs.account = layout!.account;
      prefs.world = path;
      persist();
      flash(tr("已创建「{0}」，首次进入时将生成地形", [config.name]));
    });
  }
}
