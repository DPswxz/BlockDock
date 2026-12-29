import 'dart:io';
import 'dart:isolate';

import 'package:bedrock_manager/i18n.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/shelf.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, manifest, rp, third;

void main() {
  late Directory temp;
  late Layout layout;
  late String resource;

  void writeText(String folder, String locale, String text) {
    File(p.join(folder, 'texts', '$locale.lang'))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('blockdock-pack-language-');
    layout = Layout(temp.path, temp.path, '测试');
    resource = p.join(layout.shared, Kind.resource.folder, 'example');
  });
  tearDown(() {
    appLanguage = 'zh';
    temp.deleteSync(recursive: true);
  });

  test('后台扫描后切换语言，双包、描述和配置无需重新读取，分组和分类不变', () async {
    final behavior = p.join(layout.shared, Kind.behavior.folder, 'example');
    final data = manifest(rp, true, dep: bp);
    data['header']['description'] = 'pack.description';
    data['subpacks'][0]['name'] = 'option.detail';
    saveJson(p.join(resource, 'manifest.json'), data);
    saveJson(p.join(behavior, 'manifest.json'), manifest(bp, false, dep: rp));
    writeText(behavior, 'zh_CN', 'pack.name=农场（行为包）');
    writeText(behavior, 'en_US', 'pack.name=Garden BP');
    writeText(
      resource,
      'zh_CN',
      'pack.name=农场（资源包）\npack.description=中文说明\noption.detail=高清',
    );
    writeText(
      resource,
      'en_US',
      '\uFEFFpack.name=§aGarden RP§r\t# note\r\npack.description=Details\noption.detail=HD## note',
    );
    writeText(resource, 'ja_JP', 'pack.name=庭園\noption.detail=高画質');
    final lib = await Isolate.run(() => layout.scan(null));
    final mods = Mods(lib);
    final pair = mods.list.single;
    final pack = pair.part(Kind.resource)!;
    expect(pair.pair, isTrue);
    expect(pair.name, '农场');
    expect(pack.description, '中文说明');
    expect(pack.subpacks['model2'], '高清');
    expect(pair.category({}), '农业与食物');
    final nameStamp = pretty.convert(pack.nameText.toJson());
    final config = StackSet()
      ..groups[Kind.resource]!.add(pack.ref.withSub('model2'));
    final original = config.copy();
    Directory(resource).deleteSync(recursive: true);
    appLanguage = 'en';
    expect(pair.name, 'Garden');
    expect(lib.names[rp], 'Garden RP');
    expect(pack.description, 'Details');
    expect(pack.subpacks['model2'], 'HD');
    expect(pair.category({}), '农业与食物');
    expect(pair.matchesSearch('农场', {}), isTrue);
    appLanguage = 'ja';
    expect(pair.name, '庭園');
    expect(pack.name, '庭園');
    expect(pretty.convert(pack.nameText.toJson()), nameStamp);
    expect(pack.description, 'Details');
    expect(pack.subpacks['model2'], '高画質');
    expect(pair.category({}), '农业与食物');
    expect(mods.forRef(Kind.resource, pack.ref), same(pair));
    expect(
      lib.toEnable(StackSet(), pack).map((x) => x.id),
      unorderedEquals([rp, bp]),
    );
    expect(config.same(original), isTrue);
  });

  test('多语言名称的存储格式与扫描、切换顺序无关，保留原文', () {
    const a = PackText('Neutral', {'zh_CN': '名称', 'ja_JP': '名前'});
    const b = PackText('Neutral', {'ja_JP': '名前', 'zh_CN': '名称'});
    expect(pretty.convert(a.toJson()), pretty.convert(b.toJson()));
    expect(const PackText('Simple').toJson(), 'Simple');
    appLanguage = 'en';
    expect(a.value, 'Neutral');
    expect(a.toJson(), {'NEUTRAL': 'Neutral', 'ja_JP': '名前', 'zh_CN': '名称'});
    expect(PackText.fromJson(a.toJson()).value, 'Neutral');
  });

  test('扫描和存档报错随语言更新，保留诊断、档名及嵌套的包类型', () async {
    final folder = p.join(layout.worlds, 'save');
    final prefs = Preferences(p.join(temp.path, 'prefs'));
    final trash = p.join(prefs.trashRoot(layout), 'broken');
    saveJson(p.join(trash, 'info.json'), {'id': third, 'origin': 'missing'});
    saveJson(p.join(trash, 'pack', 'manifest.json'), manifest(rp, true));
    saveJson(p.join(resource, 'manifest.json'), manifest('bad-id', true));
    saveJson(p.join(folder, Kind.resource.file), {});
    saveJson(p.join(folder, 'world_behavior_pack_history.json'), {
      'packs': [
        {'uuid': 'bad-history'},
      ],
    });
    File(p.join(folder, 'level.dat')).writeAsStringSync('test');
    File(p.join(folder, 'levelname.txt')).writeAsStringSync('My {0} 世界');
    final (world, lib, shelf) = await Isolate.run(() {
      final world = World.read(folder);
      final lib = layout.scan(world);
      return (world, lib, Shelf.scan(layout, prefs, [world], lib));
    });
    expect(world.error, contains('资源包配置不是列表'));
    expect(lib.warnings.join(), contains('无效的包 UUID'));
    expect(shelf.warnings.join(), contains('回收站清单与文件不一致'));
    appLanguage = 'en';
    expect(
      world.error,
      contains('${Kind.resource.label} settings must be a list'),
    );
    expect(lib.warnings, contains('example  Invalid pack UUID  bad-id'));
    expect(
      lib.warnings,
      contains('Cannot read previous names for ${Kind.behavior.label}'),
    );
    expect(
      shelf.warnings,
      contains('Invalid ${Kind.behavior.label} history in “My {0} 世界”'),
    );
    expect(
      shelf.warnings.join(),
      contains('Trash manifest does not match files.'),
    );
    appLanguage = 'ja';
    expect(world.error, contains('${Kind.resource.label} 設定が一覧ではありません'));
    expect(lib.warnings.join(), contains('無効なパック UUID  bad-id'));
    expect(shelf.warnings.join(), contains('ごみ箱の記録とファイルが一致しません'));
    expect(shelf.warnings.join(), contains('My {0} 世界'));
  });

  test('仅有单语译名时使用现有译名，清单直写名称保持原样', () {
    final data = manifest(rp, true);
    saveJson(p.join(resource, 'manifest.json'), data);
    writeText(resource, 'zh_CN', 'pack.name=唯一译名');
    writeText(resource, 'en_US', 'pack.name=  ## no title');
    appLanguage = 'en';
    expect(Pack.read(resource, null, Source.local).name, '唯一译名');
    data['header']['name'] = 'Custom Name';
    saveJson(p.join(resource, 'manifest.json'), data);
    final pack = Pack.read(resource, null, Source.local);
    appLanguage = 'zh';
    expect(pack.name, 'Custom Name');
    expect(pack.subpacks['model2'], '模型二');
  });

  test('模板、缺失包及世界历史的译名随界面切换，存档名保持原样', () {
    final folder = p.join(temp.path, 'template');
    final data = manifest(third, false);
    data['modules'][0]['type'] = 'world_template';
    saveJson(p.join(folder, 'manifest.json'), data);
    File(p.join(folder, 'level.dat')).writeAsStringSync('test');
    File(p.join(folder, 'levelname.txt')).writeAsStringSync('My Save');
    writeText(folder, 'zh_CN', 'pack.name=冒险模板');
    writeText(folder, 'en_US', 'pack.name=Adventure Template');
    saveJson(p.join(folder, 'world_resource_pack_history.json'), {
      'packs': [
        {
          'uuid': rp,
          'version': [1, 0, 3],
          'name': {'zh_CN': '§b历史包§r', 'ja_JP': '履歴', 'en_US': 'Past Pack'},
        },
      ],
    });
    final template = WorldTemplate.read(folder);
    final world = World.read(folder);
    final lib = layout.scan(world);
    final shelf = Shelf.scan(layout, Preferences(p.join(temp.path, 'prefs')), [
      world,
    ], lib);
    final missing = lib.lookup(
      Kind.resource,
      Ref({
        'pack_id': rp,
        'version': [1, 0, 3],
      }),
    );
    expect(template.title, '冒险模板');
    expect(missing.name, '历史包');
    expect(shelf.missing.single.name, '历史包');
    appLanguage = 'en';
    expect(template.title, 'Adventure Template');
    expect(missing.name, 'Past Pack');
    expect(shelf.missing.single.name, 'Past Pack');
    appLanguage = 'ja';
    expect(template.title, 'Adventure Template');
    expect(missing.name, '履歴');
    expect(shelf.missing.single.name, '履歴');
    expect(world.name, 'My Save');
    expect(shelf.missing.single.worlds, {'My Save'});
  });
}
