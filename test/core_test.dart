import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/world_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const bp = '11111111-1111-1111-1111-111111111111';
const rp = '22222222-2222-2222-2222-222222222222';
const third = '33333333-3333-3333-3333-333333333333';
Json manifest(String id, bool resource, {String? dep}) => {
  'format_version': 2,
  'header': {
    'name': 'pack.name',
    'uuid': id,
    'version': resource ? [1, 0, 3] : '1.0.3',
  },
  'modules': [
    {
      'type': resource ? 'resources' : 'data',
      'uuid': '44444444-4444-4444-4444-444444444444',
      'version': [1, 0, 3],
    },
  ],
  if (dep != null)
    'dependencies': [
      {'uuid': dep, 'version': '1.0.3'},
      {'module_name': '@minecraft/server', 'version': '2.0.0'},
    ],
  if (resource)
    'subpacks': [
      {'folder_name': 'model2', 'name': '模型二'},
    ],
};
List<int> zip(Map<String, List<int>> files) {
  final a = Archive();
  files.forEach((name, bytes) => a.add(ArchiveFile.bytes(name, bytes)));
  return ZipEncoder().encode(a);
}

void expectWorldMode(
  List<int> data, {
  required bool creative,
  required bool cheats,
}) {
  final level = latin1.decode(data);
  void flag(String name, bool enabled) {
    expect(name.allMatches(level), hasLength(1));
    expect(
      level.codeUnitAt(level.indexOf(name) + name.length),
      enabled ? 1 : 0,
      reason: name,
    );
  }

  expect(
    level,
    contains(
      creative ? 'GameType\x01\x00\x00\x00' : 'GameType\x00\x00\x00\x00',
    ),
  );
  flag('commandsEnabled', cheats);
  flag('cheatsEnabled', cheats);
  flag('hasBeenLoadedInCreative', creative || cheats);
  expect(level, isNot(contains('showcoordinates')));
}

void main() {
  late Directory temp;
  late Preferences prefs;
  late Layout layout;
  late String addon;
  late World world;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('blockdock-test-');
    final root = p.join(temp.path, 'Minecraft Bedrock', 'Users');
    final account = p.join(root, '123', 'games', 'com.mojang');
    final shared = p.join(root, 'Shared', 'games', 'com.mojang');
    layout = Layout(account, shared, '测试', users: root);
    prefs = Preferences(p.join(temp.path, 'app'));
    final save = p.join(layout.worlds, 'test=');
    Directory(save).createSync(recursive: true);
    File(p.join(save, 'level.dat')).writeAsStringSync('test');
    File(p.join(save, 'levelname.txt')).writeAsStringSync('测试世界');
    world = World.read(save);
    addon = p.join(temp.path, '双包.mcaddon');
    File(addon).writeAsBytesSync(
      zip({
        'pack/a.mcpack': zip({
          'manifest.json': utf8.encode(
            jsonEncode(manifest(bp, false, dep: rp)),
          ),
          'texts/zh_CN.lang': utf8.encode('pack.name=§a农场 · 测试§r\t## 备注'),
        }),
        'pack/b.mcpack': zip({
          'BP/manifest.json': utf8.encode(
            jsonEncode(manifest(rp, true, dep: bp)),
          ),
        }),
      }),
    );
  });
  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('轻量文件比对覆盖商城、开发包、世界、模板和回收站，忽略其它缓存', () {
    final local = Layout.custom(layout.account);
    final trash = prefs.trashRoot(local);
    StoreStamp capture() => libraryStamp(local, world.path, trash)!;
    final start = capture();
    expect(capture(), start);
    final store = local.store!;
    Directory(store).createSync(recursive: true);
    final emptyStore = capture();
    expect(emptyStore, isNot(start));
    saveJson(p.join(store, 'unrelated.json'), {});
    expect(capture(), emptyStore);
    for (final file in [
      p.join(store, 'behavior_packs', 'shop', 'manifest.json'),
      p.join(
        local.shared,
        'development_resource_packs',
        'dev',
        'manifest.json',
      ),
      p.join(local.shared, 'behavior_packs', 'custom', 'manifest.json'),
      p.join(world.path, 'resource_packs', 'embedded', 'manifest.json'),
      p.join(
        store,
        'world_templates',
        'temp',
        'resource_packs',
        'sub',
        'manifest.json',
      ),
      p.join(trash, 'demo', 'info.json'),
      p.join(world.path, Kind.resource.file),
    ]) {
      final before = capture();
      saveJson(file, {'v': 1});
      final added = capture();
      expect(added, isNot(before), reason: file);
      saveJson(file, {'v': 12345});
      final edited = capture();
      expect(edited, isNot(added), reason: file);
      File(file).deleteSync();
      expect(capture(), isNot(edited), reason: file);
    }
  });

  test('识别账号、Shared 与 UWP；未配置世界不会写入文件', () {
    final env = {'APPDATA': temp.path, 'LOCALAPPDATA': temp.path};
    final data = Layout.detect(environment: env).single;
    expect(data.shared, layout.shared);
    expect(data.listWorlds().single.name, '测试世界');
    expect(world.config.length, 0);
    expect(Directory(world.path).listSync().length, 2);
    final legacy = p.join(
      temp.path,
      'Packages',
      'Microsoft.MinecraftUWP_8wekyb3d8bbwe',
      'LocalState',
      'games',
      'com.mojang',
      'minecraftWorlds',
      'abc',
    );
    Directory(legacy).createSync(recursive: true);
    expect(Layout.detect(environment: env).length, 2);
  });
  test('批量安装嵌套包、识别双向依赖、隐藏与预设持久化、写入恢复、移除恢复', () async {
    expect(install(layout, [addon]).length, 2);
    final lib = layout.scan(world);
    expect(lib.warnings, isEmpty);
    expect(lib.packs.length, 2);
    final a = lib.packs.firstWhere((x) => x.id == bp);
    expect(a.name, '农场 · 测试');
    final next = StackSet();
    for (final pack in lib.toEnable(next, a)) {
      next[pack.kind].add(
        pack.kind == Kind.resource ? pack.ref.withSub('model2') : pack.ref,
      );
    }
    expect(lib.issues(next), isEmpty);
    expect(lib.toDisable(next, a).length, 2);
    expect(
      lib.issues(
        StackSet.parse({
          'behavior': next.encode(Kind.behavior),
          'resource': [],
        }),
      ),
      isNotEmpty,
    );
    prefs.presets['测试'] = next.copy();
    prefs.hidden.add(bp);
    prefs.save();
    final saved = Preferences.load(prefs.home);
    expect(saved.presets['测试']!.same(next), isTrue);
    expect(saved.hidden, contains(bp));
    final noResource = Library([a], {}, []);
    expect(noResource.availableSubset(next).length, 0);
    expect(lib.availableSubset(next).same(next), isTrue);
    expect(next.length, 2);
    prefs.apply(layout, world, next);
    final active = World.read(world.path);
    expect(active.config[Kind.resource].single.sub, 'model2');
    expect(active.config.length, 2);
    expect(() => TrashItem.remove(layout, prefs, a), throwsA(isA<Problem>()));
    final backup = await backupWorld(prefs, active);
    final archive = ZipDecoder().decodeBytes(
      File(backup).readAsBytesSync(),
      verify: true,
    );
    expect(archive.findFile('level.dat')!.content, utf8.encode('test'));
    expect(() => install(layout, [addon]), throwsA(isA<Problem>()));
    final prior = StackSet.parse(
      readObject(
        p.join(prefs.backups(layout, world).first.path, 'before.json'),
      ),
    );
    prefs.apply(layout, active, prior);
    expect(World.read(world.path).config.length, 0);
    expect(prefs.backups(layout, world).length, 2);
    TrashItem.remove(layout, prefs, a);
    expect(layout.scan(null).packs.length, 0);
    final item = TrashItem.list(layout, prefs).single;
    expect(item.pack.name, a.name);
    item.restore(layout, prefs);
    expect(layout.scan(null).packs.length, 2);
    expect(TrashItem.list(layout, prefs), isEmpty);
  });
  test('不同账号也会阻止删除正在使用的包', () {
    install(layout, [addon]);
    final pack = layout.scan(null).packs.first;
    final other = p.join(
      layout.users!,
      '456',
      'games',
      'com.mojang',
      'minecraftWorlds',
      'abc',
      pack.kind.file,
    );
    saveJson(other, [pack.ref.data]);
    expect(
      () => TrashItem.remove(layout, prefs, pack),
      throwsA(isA<Problem>()),
    );
    expect(Directory(pack.path!).existsSync(), isTrue);
  });
  test('排序保留扩展字段、原始备份与未触碰的资源配置，拒绝外部修改', () {
    final file = p.join(world.path, Kind.behavior.file);
    final raw =
        '[ {"pack_id":"$bp","version":[1,2,3],"custom":true}, {"pack_id":"$third","version":[3,4,5]} ]';
    File(file).writeAsStringSync(raw);
    final current = World.read(world.path);
    final config = current.config.copy()..move(Kind.behavior, 0, 1);
    prefs.apply(layout, current, config);
    final after = World.read(world.path);
    expect(after.config[Kind.behavior].last.data['custom'], true);
    expect(after.config[Kind.behavior].first.id, third);
    expect(after.raw[Kind.resource], null);
    expect(
      File(
        p.join(prefs.backups(layout, current).single.path, Kind.behavior.file),
      ).readAsStringSync(),
      raw,
    );
    expect(
      () => prefs.apply(layout, current, StackSet()),
      throwsA(isA<Problem>()),
    );
    File(file).writeAsStringSync('broken');
    expect(World.read(world.path).error, isNotNull);
    expect(
      () => prefs.apply(layout, after, StackSet()),
      throwsA(isA<Problem>()),
    );
    expect(File(file).readAsStringSync(), 'broken');
  });
  test('拒绝路径穿越、重复包和无效包，整批不写入', () {
    final bad = File(p.join(temp.path, 'bad.zip'));
    for (final path in [
      '../file',
      'C:/bad',
      'x:stream',
      '/override',
      'folder\\..\\x',
      'aux.txt',
    ]) {
      bad.writeAsBytesSync(
        zip({
          path: [0],
        }),
      );
      expect(() => install(layout, [addon, bad.path]), throwsA(isA<Problem>()));
      expect(layout.scan(null).packs, isEmpty);
    }
    bad.writeAsBytesSync(
      zip({
        'readme.txt': [0],
      }),
    );
    expect(() => install(layout, [addon, bad.path]), throwsA(isA<Problem>()));
    expect(() => install(layout, [addon, addon]), throwsA(isA<Problem>()));
    expect(layout.scan(null).packs, isEmpty);
  });
  test('原生命令开关默认跟随游戏模式，手动更改不切换游戏模式或添加行为包', () {
    for (final creative in [false, true]) {
      final defaults = NewWorld(
        name: '默认',
        seed: 1,
        packs: StackSet(),
        creative: creative,
      );
      expectWorldMode(defaults.level(), creative: creative, cheats: creative);
      final custom = NewWorld(
        name: creative ? '关闭命令的创造' : '开启命令的生存',
        seed: 1,
        packs: StackSet(),
        creative: creative,
        cheats: !creative,
      );
      final path = custom.create(layout);
      expectWorldMode(
        File(p.join(path, 'level.dat')).readAsBytesSync(),
        creative: creative,
        cheats: !creative,
      );
      expect(World.read(path).config.length, 0);
      expect(
        Directory(p.join(path, Kind.behavior.folder)).existsSync(),
        isFalse,
      );
    }
  });

  test('新建世界忽略旧预设中的免伤脚本引用，保留原预设', () {
    final preset = StackSet();
    preset[Kind.behavior].add(
      Ref({
        'pack_id': '5e788d31-f29d-4937-bc49-523a0a037ea3',
        'version': [1, 0, 0],
      }),
    );
    final spec = NewWorld(name: '旧预设', seed: 1, packs: preset);
    expect(spec.packs.length, 0);
    expect(preset.length, 1);
    final path = spec.create(layout);
    expect(World.read(path).config.length, 0);
    expect(Directory(p.join(path, Kind.behavior.folder)).existsSync(), isFalse);
  });

  test('全局专属包和缺少依赖的独立包在新建预检与写入时都会被拦截', () {
    final global = manifest(rp, true);
    global['header']['pack_scope'] = 'global';
    saveJson(
      p.join(layout.shared, 'resource_packs', 'global', 'manifest.json'),
      global,
    );
    saveJson(
      p.join(layout.shared, 'behavior_packs', 'bp', 'manifest.json'),
      manifest(bp, false, dep: rp),
    );
    final preset = StackSet();
    for (final pack in layout.scan(null).packs) {
      preset[pack.kind].add(pack.ref);
    }
    expect(NewWorld.checkPreset(layout, preset).skipped.length, 2);
    expect(preset.length, 2);
    expect(
      () => NewWorld(name: '全局', seed: 1, packs: preset).create(layout),
      throwsA(isA<Problem>()),
    );
    preset[Kind.resource].clear();
    expect(NewWorld.checkPreset(layout, preset).available.length, 0);
    expect(
      () => NewWorld(name: '依赖', seed: 1, packs: preset).create(layout),
      throwsA(isA<Problem>()),
    );
    expect(layout.listWorlds().length, 1);
  });

  test('离线创建新世界与新库，旧世界不变，不能覆盖同名', () {
    final spec = NewWorld(
      name: '林间小屋',
      seed: -889988,
      packs: StackSet(),
      flat: true,
      creative: true,
    );
    final path = spec.create(layout);
    final bytes = File(p.join(path, 'level.dat')).readAsBytesSync();
    expect(
      ByteData.sublistView(bytes).getInt32(4, Endian.little),
      bytes.length - 8,
    );
    expect(
      File(p.join(path, 'db', 'CURRENT')).readAsStringSync(),
      'MANIFEST-000002\n',
    );
    expect(World.read(path).name, '林间小屋');
    expect(() => spec.create(layout), throwsA(isA<Problem>()));
    expect(layout.listWorlds().length, 2);
    expect(File(p.join(world.path, 'level.dat')).readAsStringSync(), 'test');
  });
}
