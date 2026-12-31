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
                                tr("{0}  {1} 个世界", [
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
                      tr("当前世界  {0}\n写入前自动备份两个包列表。载入后需点「应用到世界」。", [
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
                        tr("{0}  启用列表与顺序", [world!.name]),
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
                        '${t.mod.type}  ${t.mod.source.label}${t.worldId == null ? "" : "  ${t.worldId}"}  v${t.pack.version}',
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
                          [
                            categoryTitle(mod.category(prefs.categories)),
                            mod.location,
                            if (x.source != Source.templateRef)
                              sizeText(mod.bytes(sizes)),
                          ].join('  '),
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
                          if (part.source != Source.templateRef)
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
                      '${library.names[entry.key] ?? entry.key}  v${entry.value}',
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
              if (x.source == Source.templateRef)
                note(tr('此世界引用了模板包，版本取自存档。未找到独立文件，无法单独安装或复制。')),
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

  Future<void> presetDetails(String name) async {
    final preset = prefs.presets[name]!.forPreset();
    var preview = library;
    WorldTemplate? matched;
    if (templates.isNotEmpty && preset.length > 0) {
      final info = await _compute(_presetTemplates, (templates, preset));
      if (!mounted) return;
      matched = templates.where((t) => t.path == info.path).firstOrNull;
      // 只为预览补全模板包。当前世界的可用包库保持独立。
      preview = Library.withNames(
        [...library.packs, ...info.packs],
        library.nameTexts,
        [],
        templateRefs: library.templateRefs,
      );
    }
    var kind = preset[Kind.resource].isEmpty && preset[Kind.behavior].isNotEmpty
        ? Kind.behavior
        : Kind.resource;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final refs = preset[kind];
          final maxHeight = (MediaQuery.sizeOf(ctx).height - 330).clamp(
            132.0,
            440.0,
          );
          return sheet(
            ctx,
            tr('预设详情 {0}', [name]),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (matched != null) ...[
                  txt(tr('匹配模板 {0}', [matched.title]), 13, accent, med),
                  gap(10),
                ],
                tabs(
                  [Kind.resource.label, Kind.behavior.label],
                  kind == Kind.resource ? 0 : 1,
                  (i) => update(
                    () => kind = i == 0 ? Kind.resource : Kind.behavior,
                  ),
                  expand: true,
                ),
                gap(10),
                if (refs.isEmpty)
                  note(tr('预设中没有{0}。', [kind.label]))
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: ListView.separated(
                      key: ValueKey(kind),
                      primary: false,
                      shrinkWrap: true,
                      itemCount: refs.length,
                      separatorBuilder: (_, _) => gap(5),
                      itemBuilder: (_, i) {
                        final ref = refs[i];
                        final pack = preview.lookup(kind, ref);
                        final sub = ref.sub;
                        final subtitle = [
                          'v${ref.version}',
                          if (sub != null && sub.isNotEmpty)
                            tr('配置 {0}', [pack.subpacks[sub] ?? sub]),
                        ].join('  ');
                        return Container(
                          padding: const EdgeInsets.fromLTRB(6, 9, 12, 9),
                          decoration: box(tile, radius: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 32,
                                child: Center(
                                  child: txt(two(i + 1), 12, muted, med),
                                ),
                              ),
                              iconFor(pack, 36),
                              gap(11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    hint(
                                      '${pack.name}\n${pack.id}',
                                      Text(
                                        pack.name,
                                        style: font(14, ink, bold),
                                      ),
                                    ),
                                    gap(3),
                                    Text(
                                      subtitle,
                                      style: font(
                                        12,
                                        pack.source == Source.unknown
                                            ? peach
                                            : muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
            width: 545,
            extra: layout == null
                ? null
                : action(
                    tr('新建世界'),
                    Icons.add_rounded,
                    () => Navigator.pop(ctx, 'create'),
                    quiet: true,
                    color: accent,
                  ),
            submit: editable ? tr('载入预设') : null,
            confirm: () => Navigator.pop(ctx, 'load'),
          );
        },
      ),
    );
    if (!mounted) return;
    if (choice == 'load') await presetAction('load', name);
    if (choice == 'create') {
      await newWorld(fromTemplate: matched, fromPreset: name);
    }
  }

  Future<void> newWorld({
    WorldTemplate? fromTemplate,
    String? fromPreset,
  }) async {
    if (layout == null) return settings();
    if (!await discard() || !mounted) return;
    var name = '',
        seed = '',
        mode = 0,
        difficulty = 2,
        terrain = 0,
        cheats = false;
    String? preset = fromPreset, error;
    WorldTemplate? template = fromTemplate;
    Widget fieldRow(List<Widget> fields) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, field) in fields.indexed) ...[
          if (index > 0) gap(14),
          Expanded(child: field),
        ],
      ],
    );

    // 保持表单路由和控件状态。只有真正创建成功或用户确认完成导入后才关闭。
    final result = await showDialog<({String? path})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Future<void> submit() async {
            if (_creatingWorld || busy != null) return;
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
            final config = NewWorld(
              name: name,
              seed: number,
              difficulty: difficulty,
              creative: mode == 1,
              flat: template == null && terrain == 1,
              template: template,
              cheats: cheats,
              packs: preset == null ? StackSet() : prefs.presets[preset]!,
            );
            update(() {
              error = null;
              _creatingWorld = true;
            });
            ({String? path})? created;
            try {
              created = await _tryCreateWorld(config);
            } catch (e) {
              if (mounted) await _worldPrompt(tr('操作未完成'), e.toString());
            } finally {
              _creatingWorld = false;
            }
            if (!ctx.mounted) return;
            if (created != null) {
              Navigator.pop(ctx, created);
            } else {
              update(() {});
            }
          }

          final form = sheet(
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
                fieldRow([
                  if (templates.isNotEmpty)
                    field(
                      tr('世界模板'),
                      DropdownButtonFormField<WorldTemplate>(
                        initialValue: template,
                        hint: txt(tr('普通世界（不使用模板）')),
                        isExpanded: true,
                        dropdownColor: tile,
                        items: [
                          DropdownMenuItem(
                            value: null,
                            child: txt(tr('普通世界（不使用模板）')),
                          ),
                          for (final t in templates)
                            DropdownMenuItem(
                              value: t,
                              enabled: t.canCreate,
                              child: txt(
                                t.canCreate
                                    ? t.title
                                    : tr('{0}  请在游戏内创建', [t.title]),
                                14,
                                t.canCreate ? ink : dim,
                              ),
                            ),
                        ],
                        onChanged: (value) => update(() {
                          template = value;
                          error = null;
                        }),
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
                          DropdownMenuItem(
                            value: null,
                            child: txt(tr('不使用预设')),
                          ),
                          for (final key in prefs.presets.keys)
                            DropdownMenuItem(value: key, child: txt(key)),
                        ],
                        onChanged: (v) => update(() => preset = v),
                      ),
                    ),
                ]),
                fieldRow([
                  field(
                    tr('游戏模式'),
                    tabs(
                      [tr('生存'), tr('创造')],
                      mode,
                      (v) => update(() {
                        if (mode != v) cheats = v == 1;
                        mode = v;
                      }),
                      expand: true,
                    ),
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
                ]),
                fieldRow([
                  field(
                    tr('世界种子'),
                    TextField(
                      style: font(14),
                      decoration: InputDecoration(hintText: tr('留空随机')),
                      onChanged: (v) => seed = v.trim(),
                    ),
                  ),
                  if (template == null)
                    field(
                      tr('地形'),
                      tabs(
                        [tr('无限'), tr('平坦')],
                        terrain,
                        (v) => update(() => terrain = v),
                        expand: true,
                      ),
                    ),
                ]),
                DockSwitch(
                  title: tr('无敌模式'),
                  subtitle: tr('使用作弊设置自定义游戏'),
                  value: cheats,
                  onChanged: (value) => update(() => cheats = value),
                ),
                if (cheats || mode == 1) ...[
                  gap(6),
                  note(
                    cheats ? tr('开启后会禁用本世界的成就。') : tr('创造模式会禁用本世界的成就。'),
                    color: peach,
                  ),
                ],
                gap(13),
                note(
                  template == null
                      ? tr("离线创建为实验功能。首次进入时由游戏生成地形。预设支持已安装的共享包、开发包和独立市场包。")
                      : tr('按模板生成地形并自动启用配套包。预设中的同版本包会保留原顺序。首次进入时由游戏验证使用权。'),
                ),
                if (error != null) note(error!, color: red),
              ],
            ),
            submit: _creatingWorld ? tr('正在创建世界文件') : tr('创建世界'),
            confirm: _creatingWorld ? null : submit,
            width: 570,
          );
          return PopScope(
            canPop: !_creatingWorld,
            child: AbsorbPointer(absorbing: _creatingWorld, child: form),
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    final path = result.path;
    if (path == null) return refreshWorlds();
    await work(tr('正在读取世界'), () async {
      showAccount = false;
      await refresh(selected: path);
      prefs.account = layout!.account;
      prefs.world = path;
      persist();
      flash(tr("已创建「{0}」，首次进入时将生成地形", [name]));
    });
  }

  Future<bool> _worldPrompt(
    String title,
    String detail, {
    String? next,
    String? file,
  }) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => sheet(
            ctx,
            title,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                note(detail, color: ink),
                if (file != null) ...[
                  gap(10),
                  SelectableText(file, style: font(12, muted)),
                ],
                gap(20),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (file != null)
                      action(
                        tr('打开目录'),
                        Icons.folder_open_rounded,
                        () => open(p.dirname(file)),
                        quiet: true,
                      ),
                    action(
                      tr('继续'),
                      Icons.arrow_back_rounded,
                      () => Navigator.pop(ctx, false),
                      primary: next == null,
                      quiet: next != null,
                    ),
                    if (next != null)
                      action(
                        next,
                        file == null
                            ? Icons.open_in_new_rounded
                            : Icons.refresh_rounded,
                        () => Navigator.pop(ctx, true),
                        primary: true,
                      ),
                  ],
                ),
              ],
            ),
            width: 490,
          ),
        ) ??
        false;
  }

  Future<({String? path})?> _tryCreateWorld(NewWorld config) async {
    // 页面上的运行状态可能已过期。提交时重新检查，直接写入仍由写入器二次核验。
    final running = widget.isGameRunning();
    if (playing != running) repaint(() => playing = running);
    if (running &&
        !await _worldPrompt(
          tr('游戏运行中'),
          tr(
            '可以回到游戏主菜单，选择「交给游戏导入」，将新世界导入游戏当前使用的账号。\n\n选择「继续」可返回原配置。若要直接写入存档，请先保存并退出基岩版游戏或关闭服务端，再点击「创建世界」。',
          ),
          next: tr('交给游戏导入'),
        )) {
      return null;
    }
    if (!mounted) return null;
    var toCreate = config;
    if (config.packs.length > 0 || config.template != null) {
      final (:available, :skipped) = await _compute(_checkPreset, (
        layout!,
        config,
      ));
      if (!mounted) return null;
      if (skipped.isNotEmpty) {
        String explain(Pack pack) {
          final x = pack.source == Source.unknown
              ? library.lookup(pack.kind, pack.ref)
              : pack;
          final reason = switch (x.source) {
            Source.template || Source.templateRef => tr('模板专属'),
            Source.world => tr('世界专属'),
            Source.unknown => tr('未找到对应版本'),
            _ when pack.source == Source.unknown => tr('未找到对应版本'),
            _ => x.globalOnly ? tr('仅限全局') : tr('缺少依赖'),
          };
          return '${x.name}  ${x.kind.label} v${x.version}  $reason';
        }

        if (!await ask(
          tr('部分预设内容无法带入新世界'),
          tr("将跳过以下包，原预设会保留。\n\n{0}\n\n继续创建将启用 {1} 个可用包。", [
            skipped.resourcesFirst.map(explain).join('\n'),
            available.length,
          ]),
          available.length == 0 ? tr('不使用预设') : tr('用可用包创建'),
        )) {
          return null;
        }
        toCreate = NewWorld(
          name: config.name,
          seed: config.seed,
          packs: available,
          template: config.template,
          flat: config.flat,
          cheats: config.cheats,
          creative: config.creative,
          difficulty: config.difficulty,
        );
      }
    }
    if (!mounted) return null;
    if (!running) return (path: await _compute(_create, (layout!, toCreate)));
    final file = await _compute(_exportWorld, (layout!, toCreate, prefs.home));
    if (!mounted) return null;
    var sent = false;
    try {
      sent = widget.sendWorldImport(file);
    } catch (_) {
      // 即使系统无法打开游戏，也保留文件和原始设置，便于手动导入。
    }
    final done = await _worldPrompt(
      sent ? tr('已请求游戏导入') : tr('请手动导入世界'),
      tr('请在游戏中确认导入结果。如果没有响应，请从游戏的「世界」页选择「导入世界」，打开下方文件。导入成功后再刷新列表。'),
      next: tr('完成并刷新'),
      file: file,
    );
    return done ? (path: null) : null;
  }
}
