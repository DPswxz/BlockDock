import 'dart:io';

import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, manifest;

void main() {
  late Directory temp;
  late Layout layout;
  late String a, b, c;

  String world(String name) {
    final path = p.join(layout.worlds, name);
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsStringSync('data');
    File(p.join(path, 'levelname.txt')).writeAsStringSync(name);
    return path;
  }

  String folder(String root, Kind k) =>
      p.join(root, k.folder, p.basename(root));

  void install(String root, {bool pair = true, bool protected = false}) {
    for (final k in Kind.values) {
      final resource = k == Kind.resource;
      if (!pair && resource) continue;
      final data = manifest(
        resource ? rp : bp,
        resource,
        dep: pair ? (resource ? bp : rp) : null,
      );
      data['header']['pack_scope'] = 'world';
      final path = folder(root, k);
      saveJson(p.join(path, 'manifest.json'), data);
      File(p.join(path, 'data.bin')).writeAsStringSync('abc');
      if (protected) saveJson(p.join(path, 'contents.json'), {});
    }
  }

  Library scan() => layout.scan(World.read(a));
  Mod pick() => Mods(scan()).list.firstWhere((m) => m.id == bp);
  Future<SharePlan> plan() => SharePlan.inspect(layout, pick());
  setUp(() {
    temp = Directory.systemTemp.createTempSync('bd-share-');
    layout = Layout(
      p.join(temp.path, 'user'),
      p.join(temp.path, 'shared'),
      '测试',
      store: p.join(temp.path, 'premium_cache'),
    );
    a = world('A');
    b = world('B');
    c = world('C');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('两个世界的相同双包只留一份，启用状态、各自顺序、子包和其他设置原样保留', () async {
    install(a);
    install(b);
    saveJson(p.join(a, 'manifest.json'), manifest(third, false));
    final active = {
      'pack_id': bp,
      'version': [1, 0, 3],
    };
    final texture = {
      'pack_id': rp,
      'version': [1, 0, 3],
      'subpack': 'model2',
    };
    final other = {
      'pack_id': third,
      'version': [2, 0, 0],
      'extra': 'keep',
    };
    saveJson(p.join(a, Kind.resource.file), [other, texture]);
    saveJson(p.join(a, Kind.behavior.file), [active, other]);
    saveJson(p.join(b, Kind.resource.file), [other]);
    final before = [World.read(a), World.read(b), World.read(c)];
    expect(canShareMod(scan(), pick()), isTrue);
    final result = await plan();
    expect(result.worlds.map((w) => w.name), ['A', 'B']);
    expect(result.savedBytes, result.bytes);
    expect(result.bytes, greaterThan(0));
    expect(result.mod.pair, isTrue);
    expect(result.mod.active(before.first.config), isTrue);
    expect(result.mod.used(before[1].config), isFalse);
    expect(await result.commit(layout), isNull);
    for (final old in before) {
      final w = World.read(old.path);
      expect(w.raw, equals(old.raw));
      final lib = layout.scan(w, allCopies: true);
      expect(lib.packs, hasLength(2));
      expect(lib.packs.every((x) => x.source == Source.local), isTrue);
      final shared = Mods(lib).list.single;
      expect(canShareMod(lib, shared), isFalse);
      expect(shared.active(w.config), old.path == a);
      expect(lib.toEnable(StackSet(), shared.main), hasLength(2));
    }
    expect(scan().embeddedKeys, isEmpty);
    expect(
      dirs(layout.shared)
          .where((d) => p.basename(d.path).startsWith('.blockdock')),
      isEmpty,
    );
  });

  test('共享目录已有同版时保留原路径，合并列表去重后仍可找到的世界副本', () async {
    install(a);
    install(layout.shared);
    final mod = pick();
    expect(mod.source, Source.local);
    expect(canShareMod(scan(), mod), isTrue);
    expect(shareLabel(mod), '合并世界副本');
    final result = await plan();
    expect(result.savedBytes, result.bytes);
    expect(await result.commit(layout), isNull);
    for (final k in Kind.values) {
      expect(Directory(folder(a, k)).existsSync(), isFalse);
      expect(pick().part(k)!.path, folder(layout.shared, k));
    }
    expect(canShareMod(scan(), pick()), isFalse);
  });

  test('单独一份外部包可直接移动，支持旧版共用根目录', () async {
    layout = Layout(layout.account, layout.account, '自定义');
    install(a, pair: false);
    final result = await plan();
    expect(result.savedBytes, 0);
    expect(await result.commit(layout), isNull);
    expect(Mods(layout.scan(World.read(c))).list.single.source, Source.local);
    expect(World.read(c).config.length, 0);
  });

  test('同版本同长度的文件内容不同也不能合并，整套都不移动', () async {
    install(a);
    install(b);
    final different = File(p.join(folder(b, Kind.resource), 'data.bin'))
      ..writeAsStringSync('xyz');
    await expectLater(plan(), throwsA(isA<Problem>()));
    expect(different.readAsStringSync(), 'xyz');
    expect(pick().pair, isTrue);
    expect(layout.scan(null).packs, isEmpty);
  });

  test('同 ID 的不同版本不跨世界合并', () async {
    install(a);
    install(b);
    final path = p.join(folder(b, Kind.behavior), 'manifest.json');
    final data = readObject(path);
    data['header']['version'] = '1.0.2';
    saveJson(path, data);
    await expectLater(plan(), throwsA(isA<Problem>()));
    expect(layout.scan(null).packs, isEmpty);
  });

  test('市场、开发、被保护的副本及世界模板不允许转换', () async {
    install(a);
    final selected = pick();
    install(b, protected: true);
    expect(canShareMod(layout.scan(World.read(b)), selected), isFalse);
    await expectLater(plan(), throwsA(isA<Problem>()));
    for (final k in Kind.values) {
      File(p.join(folder(b, k), 'contents.json')).deleteSync();
    }
    final template = p.join(layout.store!, 'world_templates', 'tpl');
    install(template);
    await expectLater(plan(), throwsA(isA<Problem>()));
    Directory(template).renameSync(p.join(temp.path, 'tpl'));
    install(layout.store!);
    expect(canShareMod(scan(), selected), isFalse);
    await expectLater(plan(), throwsA(isA<Problem>()));
    Directory(layout.store!).renameSync(p.join(temp.path, 'store'));
    install(layout.shared);
    for (final k in Kind.values) {
      Directory(p.join(layout.shared, k.folder))
          .renameSync(p.join(layout.shared, 'development_${k.folder}'));
    }
    expect(canShareMod(scan(), selected), isFalse);
    await expectLater(
      SharePlan.inspect(layout, selected),
      throwsA(isA<Problem>()),
    );
    expect(Directory(folder(a, Kind.resource)).existsSync(), isTrue);
  });

  test('确认前修改配置、增加副本、修改文件都会使原计划失效', () async {
    install(a);
    final result = await plan();
    final config = p.join(a, Kind.behavior.file);
    saveJson(config, [
      {'pack_id': bp, 'version': '1.0.3'},
    ]);
    await expectLater(result.commit(layout), throwsA(isA<Problem>()));
    File(config).deleteSync();
    final file = File(p.join(folder(a, Kind.behavior), 'data.bin'));
    file.writeAsStringSync('zzz');
    await expectLater(result.commit(layout), throwsA(isA<Problem>()));
    file.writeAsStringSync('abc');
    install(b);
    await expectLater(result.commit(layout), throwsA(isA<Problem>()));
    expect(file.existsSync(), isTrue);
    expect(layout.scan(null).packs, isEmpty);
  });

  test('目标被占用时不覆盖，另一种包也保持原位', () async {
    install(a);
    final result = await plan();
    final target = p.join(
      layout.shared,
      Kind.resource.folder,
      'bd_2222222222222222',
    );
    final existing = File(target)
      ..createSync(recursive: true)
      ..writeAsStringSync('keep');
    await expectLater(result.commit(layout), throwsA(isA<Problem>()));
    expect(existing.readAsStringSync(), 'keep');
    expect(pick().pair, isTrue);
    expect(layout.scan(null).packs, isEmpty);
  });

  test('仅资源包已共享时从任一行操作均可识别整套，合并重复的一侧', () async {
    install(a);
    final path = folder(layout.shared, Kind.resource);
    Directory(path).createSync(recursive: true);
    for (final file in Directory(
      folder(a, Kind.resource),
    ).listSync().whereType<File>()) {
      file.copySync(p.join(path, p.basename(file.path)));
    }
    final lib = scan();
    final mods = Mods(lib).list;
    expect(mods, hasLength(2));
    for (final mod in mods) {
      expect(canShareMod(lib, mod), isTrue);
      expect(shareSelection(lib, mod).pair, isTrue);
    }
    final result = await SharePlan.inspect(
      layout,
      shareSelection(lib, mods.first),
    );
    expect(result.savedBytes, inExclusiveRange(0, result.bytes));
    expect(await result.commit(layout), isNull);
    expect(scan().embeddedKeys, isEmpty);
    expect(pick().pair, isTrue);
    expect(pick().part(Kind.resource)!.path, path);
  });

  test('资源包目录无法创建时，已移动和暂存的行为包都退回原位', () async {
    install(a);
    install(b);
    final result = await plan();
    final blocked = File(p.join(layout.shared, Kind.resource.folder))
      ..createSync(recursive: true);
    await expectLater(
      result.commit(layout),
      throwsA(isA<FileSystemException>()),
    );
    expect(blocked.existsSync(), isTrue);
    for (final w in [a, b]) {
      for (final k in Kind.values) {
        expect(
          File(p.join(folder(w, k), 'data.bin')).readAsStringSync(),
          'abc',
        );
      }
    }
    expect(
      dirs(layout.shared)
          .where((d) => p.basename(d.path).startsWith('.blockdock')),
      isEmpty,
    );
    expect(layout.scan(null).packs, isEmpty);
  });
}
