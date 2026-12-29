import 'dart:io';

import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/world_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, manifest;

const templateId = 'aaaaaaaa-1111-2222-3333-444444444444';
const otherId = 'bbbbbbbb-1111-2222-3333-444444444444';
const extra = '55555555-5555-5555-5555-555555555555';

Ref ref(String id) => Ref({
  'pack_id': id,
  'version': [1, 0, 3],
});

void main() {
  late Directory temp;
  late Layout layout;
  late WorldTemplate template;

  WorldTemplate installTemplate(String id, StackSet packs) {
    final root = p.join(layout.store!, 'world_templates', id);
    const title = 'Better on Bedrock v1.2.2';
    saveJson(p.join(root, 'manifest.json'), {
      'format_version': 2,
      'header': {
        'name': title,
        'uuid': id,
        'version': [1, 1, 32],
        'allow_random_seed': true,
        'lock_template_options': false,
        'base_game_version': '*',
      },
      'modules': [
        {'type': 'world_template'},
      ],
    });
    File(p.join(root, 'levelname.txt')).writeAsStringSync(title);
    File(p.join(root, 'level.dat')).writeAsBytesSync(
      NewWorld(name: title, seed: 1, packs: StackSet()).level(),
    );
    for (final kind in Kind.values) {
      saveJson(p.join(root, kind.file), packs.encode(kind));
      for (final pack in packs[kind]) {
        final dir = p.join(root, kind.folder, pack.id);
        final dep = switch (pack.id) {
          bp => rp,
          rp => bp,
          _ => null,
        };
        saveJson(
          p.join(dir, 'manifest.json'),
          manifest(pack.id, kind == Kind.resource, dep: dep),
        );
        saveJson(p.join(dir, 'contents.json'), {});
      }
    }
    return WorldTemplate.read(root);
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('blockdock-template-');
    layout = Layout(
      p.join(temp.path, 'account'),
      p.join(temp.path, 'shared'),
      '测试',
      store: p.join(temp.path, 'premium_cache'),
    );
    Directory(layout.worlds).createSync(recursive: true);
    final base = StackSet();
    base[Kind.behavior].add(ref(bp));
    base[Kind.resource].add(ref(rp));
    template = installTemplate(templateId, base);
  });
  tearDown(() => temp.deleteSync(recursive: true));

  NewWorld spec(StackSet preset) =>
      NewWorld(name: '模板生存', seed: -42, packs: preset, template: template);

  test('无预设时自动启用模板双包，新存档引用原模板且拥有独立数据库', () {
    final level = File(p.join(template.path, 'level.dat'));
    final before = level.readAsBytesSync();
    final empty = StackSet();
    final plan = NewWorld.checkPreset(layout, empty, template: template);
    expect(plan.skipped, isEmpty);
    expect(plan.available.length, 2);
    final world = World.read(spec(empty).create(layout));
    expect(empty.length, 0);
    expect(world.name, '模板生存');
    expect(world.metadata.incomplete, isFalse);
    expect(world.metadata.templateId, template.id);
    expect(world.metadata.templateVersion, template.version);
    expect(world.config.same(plan.available), isTrue);
    expect(File(p.join(world.path, 'db', 'CURRENT')).existsSync(), isTrue);
    final lib = layout.scan(world);
    expect(lib.issues(world.config), isEmpty);
    for (final k in Kind.values) {
      final pack = lib.lookup(k, world.config[k].single);
      expect(pack.source, Source.template);
      expect(p.isWithin(template.path, pack.path!), isTrue);
      expect(
        Directory(p.join(world.path, k.folder, pack.id)).existsSync(),
        isFalse,
      );
    }
    expect(level.readAsBytesSync(), before);
    expect(Directory(p.join(template.path, 'db')).existsSync(), isFalse);
    expect(layout.scan(null).packs, isEmpty);
  });

  test('匹配预设去重并保持两个列表的独立顺序及子包，部分预设补齐双向依赖', () {
    saveJson(
      p.join(layout.store!, 'resource_packs', 'market', 'manifest.json'),
      manifest(third, true),
    );
    saveJson(
      p.join(layout.shared, 'behavior_packs', 'shared', 'manifest.json'),
      manifest(extra, false, dep: rp),
    );
    final preset = StackSet();
    preset[Kind.resource].addAll([ref(third), ref(rp).withSub('model2')]);
    preset[Kind.behavior].addAll([ref(bp), ref(extra)]);
    final original = preset.copy();
    final plan = NewWorld.checkPreset(layout, preset, template: template);
    expect(plan.skipped, isEmpty);
    expect(plan.available.same(original), isTrue);
    final world = World.read(spec(plan.available).create(layout));
    expect(world.config.same(original), isTrue);
    expect(preset.same(original), isTrue);
    expect(layout.scan(world).issues(world.config), isEmpty);

    final partial = preset.copy();
    partial[Kind.resource].removeLast();
    final complete = NewWorld.checkPreset(layout, partial, template: template);
    expect(complete.skipped, isEmpty);
    expect(complete.available.length, 4);
    expect(complete.available.find(Kind.resource, rp), isNotNull);
    expect(partial.length, 3);
  });

  test('普通世界和其他同名模板不能借用专属包，写入前再次校验', () {
    final other = StackSet();
    other[Kind.resource].add(ref(third));
    installTemplate(otherId, other);
    final plan = NewWorld.checkPreset(layout, other, template: template);
    expect(plan.skipped.single.id, third);
    expect(plan.available.all.map((r) => r.id), unorderedEquals([bp, rp]));
    expect(NewWorld.checkPreset(layout, plan.available).available.length, 0);
    expect(() => spec(other).create(layout), throwsA(isA<Problem>()));
    expect(layout.listWorlds(), isEmpty);
  });

  test('预检后必需的模板资源包消失时不能创建缺失依赖的世界', () {
    final plan = NewWorld.checkPreset(layout, StackSet(), template: template);
    final folder = p.join(template.path, Kind.resource.folder, rp);
    Directory(folder).renameSync(p.join(temp.path, 'removed-pack'));
    expect(() => spec(plan.available).create(layout), throwsA(isA<Problem>()));
    expect(Directory(layout.worlds).listSync(), isEmpty);
  });

  for (final removed in [true, false]) {
    test('预检后模板${removed ? '已移除' : '版本变化'}时拒绝创建并保留原文件', () {
      final plan = NewWorld.checkPreset(layout, StackSet(), template: template);
      final pending = spec(plan.available);
      if (removed) {
        Directory(template.path).renameSync(p.join(temp.path, 'removed'));
      } else {
        final path = p.join(template.path, 'manifest.json');
        final data = readObject(path);
        data['header']['version'] = [1, 1, 33];
        saveJson(path, data);
      }
      expect(() => pending.create(layout), throwsA(isA<Problem>()));
      expect(Directory(layout.worlds).listSync(), isEmpty);
    });
  }
}
