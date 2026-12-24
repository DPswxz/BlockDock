import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/mods.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, manifest, zip;

class FailSecond extends Preferences {
  FailSecond(super.home);
  int changes = 0;
  @override
  void apply(Layout layout, World world, StackSet next) {
    if (++changes == 2) throw Problem('模拟第二个世界写入失败');
    super.apply(layout, world, next);
  }
}

void main() {
  late Directory root;
  late Layout layout;
  late Preferences prefs;
  late String original;
  String addon(
    String version, {
    bool single = false,
    String text = '新文件',
    bool official = false,
  }) {
    final files = <String, List<int>>{};
    for (final id in [bp, if (!single) rp]) {
      final data = manifest(id, id == rp, dep: id == bp ? rp : bp);
      data['header']['version'] = version;
      data['header']['name'] = '家具建造器';
      data['dependencies'][0]['version'] = version;
      files['$id/manifest.json'] = utf8.encode(jsonEncode(data));
      files['$id/fixture.txt'] = utf8.encode(text);
      if (official) {
        files['$id/contents.json'] = [1];
        files['$id/signatures.json'] = [2];
      }
    }
    final f = File(p.join(root.path, '${unique()}.mcaddon'));
    f.writeAsBytesSync(zip(files));
    return f.path;
  }

  World createWorld(String name) {
    final folder = p.join(layout.worlds, name);
    Directory(folder).createSync(recursive: true);
    File(p.join(folder, 'level.dat')).writeAsStringSync('fixture');
    File(p.join(folder, 'levelname.txt')).writeAsStringSync(name);
    for (final kind in Kind.values) {
      saveJson(p.join(folder, kind.file), [
        if (kind == Kind.resource)
          {
            'pack_id': third,
            'version': [1, 2, 0],
          },
        {
          'pack_id': kind == Kind.behavior ? bp : rp,
          'version': [1, 0, 3],
          if (kind == Kind.resource) 'subpack': 'model2',
          'other': 42,
        },
      ]);
    }
    return World.read(folder);
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('bd-upgrade');
    layout = Layout(
      p.join(root.path, 'account'),
      p.join(root.path, 'shared'),
      '演示',
      store: p.join(root.path, 'premium_cache'),
    );
    Directory(layout.store!).createSync();
    prefs = Preferences(p.join(root.path, 'app'));
    original = addon('1.0.3', text: '原文件');
    install(layout, [original]);
  });
  tearDown(() => root.deleteSync(recursive: true));
  String content(Pack x) =>
      File(p.join(x.path!, 'fixture.txt')).readAsStringSync();
  void intact() {
    final live = layout.scan(null).packs;
    expect(live.length, 2);
    expect(live.map(content), everyElement('原文件'));
    expect(TrashItem.list(layout, prefs), isEmpty);
  }

  test('本机第三方双包与商城商品同 ID，不因同名、文件夹名或世界引用误判为已购买', () {
    AccountOffer item(List<String> ids) => AccountOffer.parse({
      'id': third,
      'name': '家具建造器',
      'type': 'addon',
      'packIds': ids,
    });
    final groups = Mods(layout.scan(null)).list;
    expect(groups.single.origin, ModOrigin.thirdParty);
    expect(groups.single.matchesSearch('第三方', {}), isTrue);
    final index = OfferIndex(groups, [], {}, scanned: true);
    expect(index.compare(item([bp, rp]))!.state, MatchState.imported);
    expect(index.compare(item([bp, third]))!.state, MatchState.overlap);
    expect(index.compare(item([third]))!.state, MatchState.absent);
    expect(
      OfferIndex(groups, [], {rp}, scanned: true).compare(item([bp])),
      isNull,
    );
    expect(Source.template.origin, isNull);
    expect(Source.unknown.origin, isNull);
    expect(Source.world.origin, isNull);
    expect(Source.development.origin, ModOrigin.thirdParty);
    expect(Source.market.origin, ModOrigin.marketplace);
  });
  test('取消、未确认、缺配套包、错误目标、重复包均保留旧文件', () {
    final batch = prepareInstall(layout, [addon('1.0.11')]);
    expect(batch.canUpdate, isTrue);
    expect(() => batch.commit(prefs), throwsA(isA<Problem>()));
    batch.dispose();
    expect(
      () => prepareInstall(layout, [addon('1.0.4', single: true)]),
      throwsA(isA<Problem>()),
    );
    expect(
      () => prepareInstall(layout, [original], target: {third}),
      throwsA(isA<Problem>()),
    );
    expect(
      () => prepareInstall(layout, [original, original]),
      throwsA(isA<Problem>()),
    );
    intact();
  });
  test('更新双包时保留顺序、扩展字段和子包，同时备份原文件及世界配置', () {
    final a = createWorld('世界甲'), b = createWorld('世界乙');
    final batch = prepareInstall(layout, [addon('1.0.12')], target: {bp, rp});
    expect(batch.affected.toSet(), {'世界甲', '世界乙'});
    expect(batch.canUpdate, isTrue);
    final packs = batch.commit(prefs, mode: InstallMode.update);
    batch.dispose();
    expect(packs.map(content), everyElement('新文件'));
    expect(packs.map((x) => x.version), everyElement('1.0.12'));
    final saved = TrashItem.list(layout, prefs).single;
    expect(saved.parts.map(content), everyElement('原文件'));
    expect(() => saved.restore(layout, prefs), throwsA(isA<Problem>()));
    for (final w in [a, b]) {
      final live = World.read(w.path).config;
      expect(live[Kind.resource].map((e) => e.id), [third, rp]);
      expect(live[Kind.resource].last.version, '1.0.12');
      expect(live[Kind.resource].last.sub, 'model2');
      expect(live[Kind.behavior].single.data['other'], 42);
      expect(prefs.backups(layout, w), hasLength(1));
    }
  });
  test('同版和降级不可点更新，覆盖安装可重装同版', () {
    final lower = prepareInstall(layout, [addon('1.0.1')]);
    expect(lower.canUpdate, isFalse);
    expect(lower.downgrade, isTrue);
    expect(
      () => lower.commit(prefs, mode: InstallMode.update),
      throwsA(isA<Problem>()),
    );
    lower.dispose();
    final batch = prepareInstall(layout, [addon('1.0.3')]);
    expect(batch.canUpdate, isFalse);
    expect(
      () => batch.commit(prefs, mode: InstallMode.update),
      throwsA(isA<Problem>()),
    );
    expect(
      batch.commit(prefs, mode: InstallMode.overwrite).map(content),
      everyElement('新文件'),
    );
    batch.dispose();
    expect(
      TrashItem.list(layout, prefs).single.parts.map(content),
      everyElement('原文件'),
    );
  });
  test('从第三方切换到官方版需明确确认，保留签名且禁止第三方替换官方文件', () {
    final w = createWorld('测试');
    final batch = prepareInstall(
      layout,
      [addon('1.0.3', official: true)],
      expected: {bp, rp},
    );
    expect(batch.old.values.first.source, Source.local);
    expect(() => batch.commit(prefs), throwsA(isA<Problem>()));
    final fresh = batch.commit(prefs, mode: InstallMode.overwrite);
    batch.dispose();
    expect(
      fresh.every((p) => p.source == Source.market && p.protected),
      isTrue,
    );
    expect(layout.scan(null, includeStore: false).packs, isEmpty);
    expect(World.read(w.path).config.same(w.config), isTrue);
    expect(() => prepareInstall(layout, [original]), throwsA(isA<Problem>()));
    final update = prepareInstall(
      layout,
      [addon('1.1.0', official: true)],
      expected: {bp, rp},
    );
    expect(update.commit(prefs, mode: InstallMode.update).length, 2);
    update.dispose();
    expect(World.read(w.path).config[Kind.behavior].single.version, '1.1.0');
  });
  CatalogPlan planFor(String? version) => CatalogPlan(layout, [
    for (final id in [bp, rp])
      (
        id: id,
        kind: id == bp ? Kind.behavior : Kind.resource,
        local: '1.0.3',
        remote: version,
      ),
  ]);
  test('预检列出受影响世界和来源，确认后新增引用会阻止下载和自动替换', () {
    createWorld('原世界');
    final plan = planFor('1.0.4');
    expect(plan.update, isTrue);
    expect(plan.converting, isTrue);
    expect(plan.affected, ['原世界']);
    plan.recheck(layout);
    createWorld('新世界');
    expect(() => plan.recheck(layout), throwsA(isA<Problem>()));
    final batch = prepareInstall(
      layout,
      [addon('1.0.4', official: true)],
      expected: {bp, rp},
    );
    try {
      expect(() => plan.authorize(batch), throwsA(isA<Problem>()));
    } finally {
      batch.dispose();
    }
    intact();
  });
  test('未标明版本时不允许静默降级，明确批准降级后只接受指定版本', () {
    final batch = prepareInstall(
      layout,
      [addon('1.0.1', official: true)],
      expected: {bp, rp},
    );
    try {
      expect(() => planFor(null).authorize(batch), throwsA(isA<Problem>()));
      expect(() => planFor('1.0.4').authorize(batch), throwsA(isA<Problem>()));
      expect(planFor('1.0.1').authorize(batch), InstallMode.overwrite);
    } finally {
      batch.dispose();
    }
    intact();
  });
  test('确认窗口打开期间世界变动则取消更新', () {
    final batch = prepareInstall(layout, [addon('1.0.4')]);
    createWorld('新加入');
    expect(
      () => batch.commit(prefs, mode: InstallMode.update),
      throwsA(isA<Problem>()),
    );
    batch.dispose();
    intact();
  });
  test('多世界更新中途失败，已写入的世界和两个包全部回滚', () {
    final a = createWorld('甲'), b = createWorld('乙');
    final fail = FailSecond(prefs.home);
    final batch = prepareInstall(layout, [addon('1.0.4')]);
    expect(
      () => batch.commit(fail, mode: InstallMode.update),
      throwsA(isA<Problem>()),
    );
    batch.dispose();
    expect(fail.changes, 2);
    for (final w in [a, b]) {
      expect(World.read(w.path).config.same(w.config), isTrue);
    }
    intact();
  });
}
