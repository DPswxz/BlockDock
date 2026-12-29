import 'i18n.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'model.dart';
import 'storage.dart';
import 'world_metadata.dart';

typedef PresetPlan = ({StackSet available, List<Pack> skipped});

// 预检和落盘都从当前账号的模板目录核对版本及默认包，避免依赖过期的扫描结果。
typedef _WorldPacks = ({
  Library library,
  StackSet selected,
  StackSet? defaults,
});

_WorldPacks _resolvePacks(
  Layout layout,
  StackSet preset,
  WorldTemplate? template,
) {
  final installed = layout.scan(null);
  if (template == null) {
    return (library: installed, selected: preset, defaults: null);
  }
  final live = WorldTemplate.scan(layout)
      .where(
        (t) =>
            t.id == template.id &&
            t.version == template.version &&
            p.equals(t.path, template.path),
      )
      .firstOrNull;
  if (live == null) throw Problem(tr('世界模板已移除或版本已更改，请刷新后重试。'));
  if (!live.canCreate) throw Problem(tr('此模板需要在基岩版中创建世界。'));
  final base = World.read(live.path);
  if (base.error != null) throw Problem(base.error!);
  final warnings = <LocalizedText>[];
  final parts = live.packs(warnings).toList();
  final selected = preset.copy();
  for (final k in Kind.values) {
    if (parts.any((x) => x.kind == k) && base.raw[k] == null) {
      throw Problem(tr('模板的默认包列表不完整，请在游戏内检查模板。'));
    }
    for (final ref in base.config[k]) {
      if (!parts.any((x) => x.kind == k && x.matches(ref) && !x.globalOnly)) {
        throw Problem(tr('模板的默认包列表不完整，请在游戏内检查模板。'));
      }
      final prior = selected.find(k, ref.id);
      if (prior == null) {
        selected[k].add(ref);
      } else if (prior.version != ref.version) {
        throw Problem(tr('预设与模板需要同一包的不同版本，请更换预设或更新模板。'));
      }
    }
  }
  if (warnings.isNotEmpty) throw Problem(tr('无法读取世界模板的包清单'));
  final library = Library.withNames(
    [
      for (final pack in parts)
        if (base.config.find(pack.kind, pack.id)?.version == pack.version) pack,
      ...installed.packs,
    ],
    {...installed.nameTexts, for (final pack in parts) pack.id: pack.nameText},
    installed.warningTexts,
  );
  return (library: library, selected: selected, defaults: base.config);
}

class NewWorld {
  final String name;
  final int seed, difficulty;
  final bool creative, flat, cheats;
  final WorldTemplate? template;
  final StackSet packs;
  NewWorld({
    required this.name,
    required this.seed,
    required StackSet packs,
    this.difficulty = 2,
    this.creative = false,
    this.flat = false,
    bool? cheats,
    this.template,
  }) : cheats = cheats ?? creative,
       packs = packs.forPreset();

  static PresetPlan checkPreset(
    Layout layout,
    StackSet preset, {
    WorldTemplate? template,
  }) {
    final (:library, :selected, :defaults) = _resolvePacks(
      layout,
      preset,
      template,
    );
    final available = library.availableSubset(
      selected,
      templateDefaults: defaults,
    );
    if (defaults != null) {
      for (final k in Kind.values) {
        if (defaults[k].any((r) => available.find(k, r.id) == null)) {
          throw Problem(tr('模板的默认包列表不完整，请在游戏内检查模板。'));
        }
      }
    }
    final skipped = [
      for (final k in Kind.values)
        for (final ref in preset[k])
          if (available.find(k, ref.id) == null) library.lookup(k, ref),
    ];
    // 仅为跳过提示补全模板包名称。不要把模板内容加入独立包库。
    final missing = {
      for (final (i, pack) in skipped.indexed)
        if (pack.source == Source.unknown) (pack.kind, pack.key): i,
    };
    if (missing.isNotEmpty) {
      final warnings = <LocalizedText>[];
      for (final t in WorldTemplate.scan(layout)) {
        for (final pack in t.packs(warnings)) {
          final i = missing.remove((pack.kind, pack.key));
          if (i != null) skipped[i] = pack;
        }
        if (missing.isEmpty) break;
      }
    }
    return (available: available, skipped: skipped);
  }

  static int randomSeed() {
    final random = Random.secure();
    return (random.nextInt(1 << 32) << 32) | random.nextInt(1 << 32);
  }

  Uint8List level() {
    if (name.trim().isEmpty ||
        name.length > 64 ||
        name.contains(RegExp(r'[\x00-\x1f]'))) {
      throw Problem(tr('请输入 1 到 64 个字符的世界名称。'));
    }
    if (difficulty < 0 || difficulty > 3) throw Problem(tr('无效的游戏难度。'));
    if (template case final t?) {
      try {
        return WorldMetadata.instantiate(
          t.path,
          id: t.id,
          version: t.version,
          name: name,
          seed: seed,
          creative: creative,
          cheats: cheats,
          difficulty: difficulty,
        );
      } on FormatException {
        throw Problem(tr('无法安全读取此模板的世界设置，请在基岩版中创建。'));
      }
    }
    final n = NbtWriter()
      ..tag(10, '')
      ..string('LevelName', name)
      ..number('StorageVersion', 10)
      ..number('WorldVersion', 1)
      ..version('MinimumCompatibleClientVersion', [1, 21, 0, 0, 0])
      ..version('lastOpenedWithVersion', [1, 21, 0, 0, 0])
      ..string('InventoryVersion', '1.21.0')
      ..string('baseGameVersion', '*')
      ..number('Generator', flat ? 2 : 1)
      ..gameMode(creative: creative, cheats: cheats)
      ..number('Difficulty', difficulty)
      ..long('RandomSeed', seed)
      ..long('LastPlayed', DateTime.now().millisecondsSinceEpoch ~/ 1000)
      ..long('Time', 0)
      ..long('currentTick', 0)
      ..long('worldStartCount', 0)
      ..number('SpawnX', 0)
      ..number('SpawnY', 32767)
      ..number('SpawnZ', 0)
      ..number('LimitedWorldOriginY', 32767)
      ..number('NetherScale', 8)
      ..number('spawnradius', 10)
      ..number('randomtickspeed', 1)
      ..number('serverChunkTickRange', 4)
      ..number('playerPermissionsLevel', 1)
      ..number('playerssleepingpercentage', 100)
      ..flag('MultiplayerGame', false)
      ..flag('MultiplayerGameIntent', false)
      ..flag('LANBroadcast', false)
      ..flag('ForceGameType', false)
      ..flag('IsHardcore', false)
      ..string(
        'FlatWorldLayers',
        jsonEncode({
          'biome_id': 1,
          'block_layers': [
            {'block_name': 'minecraft:bedrock', 'count': 1},
            {'block_name': 'minecraft:dirt', 'count': 2},
            {'block_name': 'minecraft:grass_block', 'count': 1},
          ],
          'encoding_version': 6,
          'preset_id': 'ClassicFlat',
          'structure_options': null,
          'world_version': 'version.post_1_18',
        }),
      );
    for (final tag in [
      'spawnMobs',
      'dodaylightcycle',
      'domobspawning',
      'naturalregeneration',
      'domobloot',
      'doentitydrops',
      'dotiledrops',
      'doweathercycle',
      'dofiretick',
      'falldamage',
      'drowningdamage',
      'firedamage',
      'freezedamage',
      'mobgriefing',
      'tntexplodes',
      'pvp',
      'showdeathmessages',
      'showtags',
      'doinsomnia',
      'recipesunlock',
      'sendcommandfeedback',
      'commandblocksenabled',
    ]) {
      n.flag(tag, true);
    }
    return n.finish();
  }

  // 从空库初始化得到的 LevelDB 元数据，不包含玩家、区块或其他世界的记录。
  void _database(String path) {
    Directory(path).createSync();
    File(p.join(path, 'CURRENT')).writeAsStringSync('MANIFEST-000002\n');
    File(p.join(path, 'MANIFEST-000002')).writeAsBytesSync(
      base64Decode(
        'Vvm4+BwAAQEabGV2ZWxkYi5CeXRld2lzZUNvbXBhcmF0b3KknIu+CAABAgMJAAMEBAA=',
      ),
    );
    File(p.join(path, '000003.log')).createSync();
  }

  String create(Layout layout) {
    requireClosed();
    final root = Directory(layout.account);
    checkUnder(root.path, layout.worlds);
    return _stage(layout, root, (temp) {
      final random = Random.secure();
      final id = base64Url.encode(List.generate(8, (_) => random.nextInt(256)));
      Directory(layout.worlds).createSync(recursive: true);
      final dest = p.join(layout.worlds, id);
      if (Directory(dest).existsSync()) throw Problem(tr('目录冲突，请重试。'));
      requireClosed();
      temp.renameSync(dest);
      return dest;
    });
  }

  // 游戏运行时仅准备导入文件。世界名称保留在存档内，文件名不使用用户输入。
  String exportForImport(Layout layout, String home) {
    final path = p.normalize(p.absolute(home, 'world-imports'));
    for (final dir in [
      layout.account,
      layout.shared,
      layout.users,
      layout.store,
    ]) {
      if (dir != null && (p.equals(dir, path) || p.isWithin(dir, path))) {
        throw Problem(tr('目录不在指定范围内。'));
      }
    }
    checkUnder(p.rootPrefix(path), path);
    final root = Directory(path)..createSync(recursive: true);
    return _stage(layout, root, (temp) {
      // 只打包临时生成的新存档。商店包及模板包仍由游戏按引用加载。
      final archive = Archive();
      final files = temp.listSync(recursive: true, followLinks: false);
      for (final file in files.whereType<File>()) {
        final relative = p.relative(file.path, from: temp.path);
        final entry = p.posix.joinAll(p.split(relative));
        archive.add(ArchiveFile.bytes(entry, file.readAsBytesSync()));
      }
      final dest = p.join(path, 'BlockDock-${unique()}.mcworld');
      final output = File(p.join(temp.path, 'world.mcworld'));
      output.writeAsBytesSync(ZipEncoder().encode(archive), flush: true);
      return output.renameSync(dest).path;
    });
  }

  String _stage(
    Layout layout,
    Directory root,
    String Function(Directory) finish,
  ) {
    var selected = packs;
    if (packs.length > 0 || template != null) {
      final resolved = _resolvePacks(layout, packs, template);
      selected = resolved.selected;
      final issues = resolved.library.issues(selected);
      if (issues.isNotEmpty) {
        throw Problem(tr("存在不可用的包或依赖：\n{0}", [issues.join('\n')]));
      }
    }
    final data = level();
    if (layout.listWorlds().any((w) => w.name == name)) {
      throw Problem(tr('已有同名世界，请更换名称。'));
    }
    final temp = root.createTempSync('.new-world-');
    try {
      File(p.join(temp.path, 'level.dat')).writeAsBytesSync(data, flush: true);
      File(p.join(temp.path, 'levelname.txt'))
          .writeAsStringSync(name, flush: true);
      _database(p.join(temp.path, 'db'));
      for (final k in Kind.values) {
        saveJson(p.join(temp.path, k.file), selected.encode(k));
      }
      final read = World.read(temp.path);
      if (read.error != null ||
          !read.config.same(selected) ||
          read.metadata.incomplete ||
          read.metadata.templateId != template?.id ||
          read.metadata.templateVersion != template?.version) {
        throw Problem(tr('存档回读失败。'));
      }
      if (template != null) {
        final issues = layout.scan(read).issues(read.config);
        if (issues.isNotEmpty) {
          throw Problem(tr("存在不可用的包或依赖：\n{0}", [issues.join('\n')]));
        }
      }
      return finish(temp);
    } finally {
      if (temp.existsSync() && p.isWithin(root.path, temp.path)) {
        temp.deleteSync(recursive: true);
      }
    }
  }
}
