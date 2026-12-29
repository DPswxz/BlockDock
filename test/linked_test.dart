import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/sizes.dart';
import 'package:bedrock_manager/shelf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, bp, rp, third;

const rb = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee';
const solo = 'ffffffff-ffff-ffff-ffff-ffffffffffff';
Pack make(String id, Kind k, {String? other}) => Pack(
  name: '模组-$id',
  id: id,
  version: '1.0.0',
  kind: k,
  source: Source.local,
  dependencies: {?other: '1.0.0'},
);

void main() {
  test('资源包与行为包分别排序，保留子包和隐藏位置，仅移出时同时停用配套包', () {
    final a = make(bp, Kind.behavior, other: rp),
        ar = make(rp, Kind.resource, other: bp);
    final b = make(third, Kind.behavior, other: rb),
        br = make(rb, Kind.resource);
    final z = make(solo, Kind.resource);
    final mods = Mods(Library([a, b, z, ar, br], {}, []));
    expect(mods.list.length, 3);
    expect(mods.of(br).pair, isTrue);
    final one = mods.enable(StackSet(), [mods.of(br)]);
    expect(one.length, 2);
    expect(mods.disable(one, mods.of(b)).length, 0);
    final list = StackSet();
    list[Kind.behavior].addAll([a.ref, b.ref]);
    list[Kind.resource].addAll([br.ref, z.ref, ar.ref.withSub('night')]);
    final before = list.copy();
    final resourceOrder = mods.visibleOrder(list, Kind.resource, {});
    expect(resourceOrder.map((row) => row.mod.key), [
      mods.of(b).key,
      mods.of(z).key,
      mods.of(a).key,
    ]);
    expect(mods.visibleOrder(list, Kind.behavior, {}).length, 2);
    expect(
      mods.visibleOrder(list, Kind.resource, {solo}).map((row) => row.index),
      [0, 2],
    );
    expect(list.same(before), isTrue);

    mods.reorder(list, Kind.resource, 0, 1, {solo});
    expect(list[Kind.resource].map((r) => r.id), [rp, solo, rb]);
    expect(list[Kind.resource].first.sub, 'night');
    expect(list.encode(Kind.behavior), before.encode(Kind.behavior));
    final resourceSnapshot = list.encode(Kind.resource);
    mods.reorder(list, Kind.behavior, 0, 1, {});
    expect(list[Kind.behavior].map((r) => r.id), [third, bp]);
    expect(list.encode(Kind.resource), resourceSnapshot);
    final preset = StackSet.parse(jsonDecode(jsonEncode(list)));
    expect(preset.same(list), isTrue);
    mods.reorder(preset, Kind.resource, 2, 0, {});
    expect(preset[Kind.resource].map((r) => r.id), [rb, rp, solo]);
    expect(preset.encode(Kind.behavior), list.encode(Kind.behavior));
    for (final part in [a, ar]) {
      final after = mods.disable(list, mods.of(part));
      expect(after[Kind.behavior].map((r) => r.id), [third]);
      expect(after[Kind.resource].map((r) => r.id), [solo, rb]);
    }
  });

  test('补齐缺失的行为包时保留资源包的位置和子包', () {
    final a = make(bp, Kind.behavior, other: rp);
    final ar = make(rp, Kind.resource);
    final z = make(solo, Kind.resource);
    final mods = Mods(Library([a, ar, z], {}, []));
    final partial = StackSet();
    partial[Kind.resource].addAll([z.ref, ar.ref.withSub('night')]);
    final next = mods.enable(partial, [mods.of(a)]);
    expect(next[Kind.behavior].single.id, bp);
    expect(next.encode(Kind.resource), partial.encode(Kind.resource));
  });

  test('名称相似及多模组共享依赖不会导致误合并', () {
    final a = make(bp, Kind.behavior, other: rp);
    final b = make(third, Kind.behavior, other: rp);
    final shared = make(rp, Kind.resource);
    final mods = Mods(Library([a, b, shared], {}, []));
    expect(mods.list.length, 3);
    expect(mods.of(a).pair, isFalse);
    expect(mods.enable(StackSet(), [mods.of(a)]).length, 2);
  });

  late Directory temp;
  late Layout layout;
  late Preferences prefs;
  late World world;
  late Mod pair;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('linked-group-');
    layout = Layout(
      p.join(temp.path, 'games', 'account'),
      p.join(temp.path, 'games', 'shared'),
      '测试',
      store: p.join(temp.path, 'premium_cache'),
    );
    prefs = Preferences(p.join(temp.path, 'config'));
    final dir = p.join(layout.worlds, 'save');
    Directory(dir).createSync(recursive: true);
    File(p.join(dir, 'level.dat')).writeAsStringSync('test');
    world = World.read(dir);
    for (final k in Kind.values) {
      final folder = p.join(layout.store!, k.folder, 'folder');
      final resource = k == Kind.resource;
      saveJson(
        p.join(folder, 'manifest.json'),
        manifest(resource ? rp : bp, resource, dep: resource ? bp : rp),
      );
      File(p.join(folder, 'contents.json')).writeAsStringSync('{}');
      final inner = Directory(p.join(folder, 'assets', '中文目录'))
        ..createSync(recursive: true);
      File(p.join(inner.path, 'item'))
          .writeAsBytesSync(List.filled(resource ? 2000 : 1000, 7));
    }
    pair = Mods(layout.scan(world)).list.single;
  });
  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('商店未启用的下载也可见，两个目录的文件长度分别正确', () {
    expect(pair.source, Source.market);
    expect(pair.parts.length, 2);
    final paths = pair.parts.map((x) => x.path!).toList();
    final sizes = scanSizes(paths);
    int total = 0;
    for (final path in paths) {
      final actual = Directory(path)
          .listSync(recursive: true)
          .whereType<File>()
          .fold<int>(0, (sum, f) => sum + f.lengthSync());
      expect(sizes[path], actual);
      total += actual;
    }
    expect(pair.bytes(sizes), total);
    expect(layout.scan(null, includeStore: false).packs, isEmpty);
  });

  test('删除整套商店下载会备份当前世界、停用、可成套恢复，恢复冲突不写入', () {
    final mods = Mods(layout.scan(world));
    final next = mods.enable(world.config, [pair]);
    prefs.apply(layout, world, next);
    final active = World.read(world.path);
    TrashItem.removeGroup(
      layout,
      prefs,
      pair,
      world: active,
      after: mods.disable(next, pair),
    );
    expect(World.read(world.path).config.length, 0);
    expect(prefs.backups(layout, world).length, 2);
    expect(layout.scan(world).packs, isEmpty);
    final item = TrashItem.list(layout, prefs).single;
    expect(item.parts.length, 2);
    final conflict = Directory(pair.parts.last.path!)..createSync();
    expect(() => item.restore(layout, prefs), throwsA(isA<Problem>()));
    expect(Directory(pair.main.path!).existsSync(), isFalse);
    conflict.deleteSync();
    item.restore(layout, prefs);
    expect(layout.scan(world).packs.length, 2);
    for (final x in pair.parts) {
      expect(File(p.join(x.path!, 'contents.json')).readAsStringSync(), '{}');
    }
  });
  World another(String name) {
    final dir = p.join(layout.worlds, name);
    Directory(dir).createSync(recursive: true);
    File(p.join(dir, 'level.dat')).writeAsStringSync('test');
    return World.read(dir);
  }

  void enable(World w) {
    for (final part in pair.parts) {
      saveJson(p.join(w.path, part.kind.file), [part.ref.data]);
    }
  }

  void embed(World w) {
    for (final part in pair.parts) {
      saveJson(
        p.join(w.path, part.kind.folder, '家具', 'manifest.json'),
        readObject(p.join(part.path!, 'manifest.json')),
      );
    }
  }

  test('普通存档双包按第三方筛选，但不算全局安装，任一包有保护标记则保留世界标签', () {
    embed(world);
    final local = Mods(layout.scan(world)).list.single;
    expect(local.origin, ModOrigin.thirdParty);
    expect(local.badgeLabel, '第三方 · 世界内');
    expect(local.matchesSearch('第三方', {}), isTrue);
    expect(local.matchesSearch('世界内', {}), isTrue);
    expect(local.canRemove, isFalse);
    final product = AccountOffer.parse({
      'name': '示例农场',
      'type': 'addon',
      'packIds': [bp, rp],
    });
    expect(
      OfferIndex([local], [], {}, scanned: true).compare(product)!.state,
      MatchState.absent,
    );
    expect(
      OfferIndex([local, pair], [], {}, scanned: true).compare(product)!.state,
      MatchState.installed,
    );
    saveJson(p.join(local.part(Kind.resource)!.path!, 'signatures.json'), {});
    final protected = Mods(layout.scan(world)).list.single;
    expect(protected.origin, isNull);
    expect(protected.badgeLabel, '世界内');
    expect(protected.matchesSearch('第三方', {}), isFalse);
    expect(pair.origin, ModOrigin.marketplace);
  });
  test('世界内模组只移除本存档的双包，回收站恢复到原路径', () {
    final other = another('第二个世界');
    for (final w in [world, other]) {
      embed(w);
      enable(w);
    }
    final local = Mods(layout.scan(world)).list.single;
    expect(local.source, Source.world);
    expect(local.canUninstall, isTrue);
    final plan = RemovalPlan.inspect(layout, local);
    expect(plan.changes.keys.single.path, world.path);
    plan.commit(layout, prefs);
    expect(World.read(world.path).config.length, 0);
    expect(World.read(other.path).config.length, 2);
    expect(local.parts.every((x) => !Directory(x.path!).existsSync()), isTrue);
    expect(layout.scan(other).packs.first.source, Source.world);
    expect(layout.scan(null).packs.length, 2);
    final t = TrashItem.list(layout, prefs).single;
    expect(t.worldId, world.id);
    t.restore(layout, prefs);
    expect(local.parts.every((x) => Directory(x.path!).existsSync()), isTrue);
    expect(World.read(world.path).config.length, 0);
  });
  test('多世界卸载分别备份，跳过有独立副本的世界', () {
    final other = another('第二个世界'), own = another('独立副本');
    embed(own);
    for (final w in [world, other, own]) {
      enable(w);
    }
    final plan = RemovalPlan.inspect(layout, pair);
    expect(plan.details.length, 2);
    expect(World.read(world.path).config.length, 2);
    plan.commit(layout, prefs);
    for (final w in [world, other]) {
      expect(World.read(w.path).config.length, 0);
      expect(prefs.backups(layout, w), hasLength(1));
    }
    expect(World.read(own.path).config.length, 2);
    expect(TrashItem.list(layout, prefs).single.parts, hasLength(2));
  });
  test('移除世界内旧副本时保留同 UUID 新版的双包引用', () {
    embed(world);
    for (final x in pair.parts) {
      saveJson(p.join(world.path, x.kind.file), [
        {
          ...x.ref.data,
          'version': [1, 0, 21],
        },
      ]);
    }
    final before = World.read(world.path);
    final plan = RemovalPlan.inspect(
      layout,
      Mods(layout.scan(world)).list.single,
    );
    expect(plan.changes, isEmpty);
    expect(plan.retained.single, contains('v1.0.21'));
    plan.commit(layout, prefs);
    expect(World.read(world.path).config.same(before.config), isTrue);
    expect(TrashItem.list(layout, prefs).single.parts.length, 2);
  });
  test('确认后新增引用须重新确认', () {
    enable(world);
    final plan = RemovalPlan.inspect(layout, pair);
    enable(another('新世界'));
    expect(() => plan.commit(layout, prefs), throwsA(isA<Problem>()));
    expect(layout.scan(null).packs.length, 2);
    expect(World.read(world.path).config.length, 2);
  });
  test('第二个世界写入失败时回滚首个世界与两个包', () {
    enable(world);
    enable(another('第二个世界'));
    final plan = RemovalPlan.inspect(layout, pair);
    final broken = File(prefs.backupRoot(layout, plan.changes.keys.last));
    broken.parent.createSync(recursive: true);
    broken.writeAsStringSync('阻止备份');
    expect(
      () => plan.commit(layout, prefs),
      throwsA(isA<FileSystemException>()),
    );
    for (final w in plan.changes.keys) {
      expect(World.read(w.path).config.same(w.config), isTrue);
    }
    expect(layout.scan(null).packs.length, 2);
    expect(TrashItem.list(layout, prefs), isEmpty);
  });
  test('永久清理只影响已回收的一整套文件，拒绝其他目录', () {
    TrashItem.removeGroup(layout, prefs, pair);
    final record = TrashItem.list(layout, prefs).single;
    final invalid = TrashItem(world.path, record.origins, record.parts);
    expect(() => invalid.purge(layout, prefs), throwsA(isA<Problem>()));
    expect(File(p.join(world.path, 'level.dat')).existsSync(), isTrue);
    record.purge(layout, prefs);
    expect(TrashItem.list(layout, prefs), isEmpty);
    expect(Directory(record.folder).existsSync(), isFalse);
  });

  test('写入世界遇到外部更改时整套移回，旧版隐藏及预设可迁移', () {
    final mods = Mods(layout.scan(world));
    final next = mods.enable(world.config, [pair]);
    prefs.apply(layout, world, next);
    expect(
      () => TrashItem.removeGroup(
        layout,
        prefs,
        pair,
        world: world,
        after: StackSet(),
      ),
      throwsA(isA<Problem>()),
    );
    expect(layout.scan(world).packs.length, 2);
    expect(TrashItem.list(layout, prefs), isEmpty);
    expect(World.read(world.path).config.same(next), isTrue);
    saveJson(p.join(prefs.home, 'settings.json'), {
      'hidden': [rp],
      'presets': {'原配置': next},
    });
    final old = Preferences.load(prefs.home);
    expect(pair.hidden(old.hidden), isTrue);
    expect(old.presets['原配置']!.same(next), isTrue);
    old.categories[pair.id] = '自建类别';
    old.save();
    expect(pair.category(Preferences.load(old.home).categories), '自建类别');
    expect(
      jsonDecode(
        File(p.join(prefs.home, 'settings.json')).readAsStringSync(),
      )['categories'],
      isNull,
    );
  });

  Shelf index() =>
      Shelf.scan(layout, prefs, layout.listWorlds(), layout.scan(world));
  test('本机历史去重、区分版本、忽略已安装项和损坏项，不将历史当成购买许可', () {
    for (final id in ['save', 'additional']) {
      final folder = p.join(layout.worlds, id);
      Directory(folder).createSync(recursive: true);
      File(p.join(folder, 'level.dat')).writeAsStringSync('test');
      File(p.join(folder, 'levelname.txt')).writeAsStringSync(id);
      saveJson(p.join(folder, 'world_behavior_pack_history.json'), {
        'packs': [
          for (final uuid in [bp, third, '错误的标识'])
            {
              'uuid': uuid,
              'name': {'en_US': 'Test', 'zh_CN': '记录测试'},
              'version': [1, 0, 3],
              'can_be_redownloaded': true,
            },
          {
            'uuid': bp,
            'version': [0, 8, 0],
            'name': {'en_US': 'Old'},
          },
        ],
      });
    }
    final shelf = index();
    expect(shelf.missing, hasLength(2));
    expect(shelf.missing.singleWhere((x) => x.id == bp).version, '0.8.0');
    expect(
      shelf.missing.singleWhere((x) => x.id == third).worlds,
      hasLength(2),
    );
    expect(shelf.missing.singleWhere((x) => x.id == third).name, '记录测试');
    expect(shelf.warnings, isNotEmpty);
    expect(shelf.restorable, isEmpty);
    expect(Directory(prefs.home).existsSync(), isFalse);
  });

  test('移走、恢复再扫描时双包始终成套，回收站排除普通模组和冲突目标', () {
    saveJson(p.join(world.path, Kind.behavior.file), [pair.main.ref.data]);
    final localFolder = p.join(layout.shared, Kind.resource.folder, 'test');
    saveJson(p.join(localFolder, 'manifest.json'), manifest(third, true));
    TrashItem.remove(
      layout,
      prefs,
      Pack.read(localFolder, Kind.resource, Source.local),
    );
    expect(index().restorable, isEmpty);
    final changed = World.read(world.path);
    TrashItem.removeGroup(
      layout,
      prefs,
      pair,
      world: changed,
      after: StackSet(),
    );
    saveJson(p.join(world.path, 'world_behavior_pack_history.json'), {
      'packs': [
        {
          'uuid': bp,
          'version': [1, 0, 3],
          'name': {'zh_CN': '测试'},
        },
      ],
    });
    expect(index().missing, isEmpty);
    final item = index().restorable.single;
    expect(item.parts, hasLength(2));
    final occupied = Directory(pair.parts.last.path!)..createSync();
    expect(index().restorable, isEmpty);
    occupied.deleteSync();
    item.restore(layout, prefs);
    expect(index().restorable, isEmpty);
    expect(index().missing, isEmpty);
    expect(Mods(layout.scan(world)).list.single.pair, isTrue);
  });

  test('回收站缺少配套文件、或清单在扫描后改变，均拒绝还原', () {
    TrashItem.removeGroup(layout, prefs, pair);
    final item = index().restorable.single;
    final path = p.join(item.folder, 'info.json');
    final meta = readObject(path);
    meta['parts'][0]['origin'] = 'moved';
    saveJson(path, meta);
    expect(() => item.restore(layout, prefs), throwsA(isA<Problem>()));
    final second = Directory(item.parts[1].path!);
    second.renameSync(p.join(temp.path, 'other'));
    expect(index().restorable, isEmpty);
    expect(index().warnings, isNotEmpty);
    expect(() => item.restore(layout, prefs), throwsA(isA<Problem>()));
    expect(layout.scan(world).packs, isEmpty);
  });
}
