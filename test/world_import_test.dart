import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/world_import.dart';
import 'package:bedrock_manager/world_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, manifest, expectWorldMode;

void main() {
  test('导入链接使用 Windows 绝对路径，特殊字符不会变成额外参数', () {
    const file = r'C:\用户 & data\A#1\BlockDock-123.mcworld';
    final link = worldImportUri(file);
    expect(link, startsWith(r'minecraft://?import=C:\'));
    expect(link, isNot(contains('&')));
    expect(link, isNot(contains('#')));
    expect(Uri.decodeComponent(link.split('import=').last), file);
    expect(() => worldImportUri('relative.mcworld'), throwsArgumentError);
    expect(() => worldImportUri(r'C:\x.zip'), throwsArgumentError);
  });

  late Directory temp;
  late Layout layout;
  late String home;
  final spec = NewWorld(name: '我的世界 / ..:?', seed: 42, packs: StackSet());
  setUp(() {
    temp = Directory.systemTemp.createTempSync('blockdock-import-');
    layout = Layout(
      p.join(temp.path, 'account'),
      p.join(temp.path, 'shared'),
      '测试',
      store: p.join(temp.path, 'store'),
    );
    home = p.join(temp.path, '方块仓 数据');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Archive decode(String path) =>
      ZipDecoder().decodeBytes(File(path).readAsBytesSync(), verify: true);

  test('导入包使用唯一安全文件名，存档文件直接位于压缩包根目录，不写游戏目录', () {
    final first = spec.exportForImport(layout, home);
    final second = spec.exportForImport(layout, home);
    expect(second, isNot(first));
    expect(p.isAbsolute(first), isTrue);
    expect(p.dirname(first), p.join(home, 'world-imports'));
    expect(p.basename(first), matches(RegExp(r'^BlockDock-\d+-\d+\.mcworld$')));
    expect(Directory(p.dirname(first)).listSync(), hasLength(2));
    final archive = decode(first);
    expect(
      archive.map((e) => e.name),
      unorderedEquals([
        'level.dat',
        'levelname.txt',
        'db/CURRENT',
        'db/MANIFEST-000002',
        'db/000003.log',
        for (final kind in Kind.values) kind.file,
      ]),
    );
    expect(utf8.decode(archive.find('levelname.txt')!.content), spec.name);
    expectWorldMode(
      archive.find('level.dat')!.content,
      creative: false,
      cheats: false,
    );
    expect(
      jsonDecode(utf8.decode(archive.find(Kind.behavior.file)!.content)),
      isEmpty,
    );
    expect(
      utf8.decode(archive.find('db/CURRENT')!.content),
      'MANIFEST-000002\n',
    );
    expect(Directory(layout.account).existsSync(), isFalse);
  });

  test('模板生存导出保留原生命令、模板及预设引用，不附加脚本或行为包', () {
    final root = p.join(layout.store!, 'world_templates', 'example');
    saveJson(p.join(root, 'manifest.json'), {
      'header': {'uuid': third, 'version': '1.1.32', 'allow_random_seed': true},
      'modules': [
        {'type': 'world_template'},
      ],
    });
    File(p.join(root, 'level.dat')).writeAsBytesSync(spec.level());
    saveJson(
      p.join(root, Kind.behavior.folder, bp, 'manifest.json'),
      manifest(bp, false),
    );
    saveJson(p.join(root, Kind.behavior.file), [
      {
        'pack_id': bp,
        'version': [1, 0, 3],
      },
    ]);
    saveJson(
      p.join(layout.store!, Kind.resource.folder, rp, 'manifest.json'),
      manifest(rp, true),
    );
    final preset = StackSet();
    preset[Kind.resource].add(
      Ref({
        'pack_id': rp,
        'version': [1, 0, 3],
        'subpack': 'model2',
      }),
    );
    final world = NewWorld(
      name: '模板生存',
      seed: -11,
      template: WorldTemplate.read(root),
      packs: preset,
      cheats: true,
    );
    final archive = decode(world.exportForImport(layout, home));
    expectWorldMode(
      archive.find('level.dat')!.content,
      creative: false,
      cheats: true,
    );
    expect(archive.any((e) => e.name.startsWith('behavior_packs/')), isFalse);
    expect(archive.any((e) => e.name.endsWith('.js')), isFalse);
    expect(archive.any((e) => e.name.startsWith('resource_packs/')), isFalse);
    final copy = Directory(p.join(temp.path, 'readback'))..createSync();
    for (final entry in archive.where((e) => !e.name.contains('/'))) {
      File(p.join(copy.path, entry.name)).writeAsBytesSync(entry.content);
    }
    final imported = World.read(copy.path);
    expect(imported.metadata.templateId, third);
    expect(imported.metadata.templateVersion, '1.1.32');
    expect(imported.config.encode(Kind.resource), preset.encode(Kind.resource));
    expect(imported.config[Kind.behavior].single.id, bp);
    expect(Directory(layout.account).existsSync(), isFalse);
  });

  test('拒绝将导出文件放进游戏目录，缺失包也不会留下半成品', () {
    for (final dir in [
      layout.account,
      layout.worlds,
      layout.shared,
      layout.store!,
    ]) {
      expect(() => spec.exportForImport(layout, dir), throwsA(isA<Problem>()));
      expect(Directory(dir).existsSync(), isFalse);
    }
    final missing = StackSet();
    missing[Kind.resource].add(
      Ref({
        'pack_id': rp,
        'version': [1, 0, 3],
      }),
    );
    final invalid = NewWorld(name: '缺失依赖', seed: 1, packs: missing);
    expect(
      () => invalid.exportForImport(layout, home),
      throwsA(isA<Problem>()),
    );
    expect(Directory(p.join(home, 'world-imports')).listSync(), isEmpty);
  });
}
