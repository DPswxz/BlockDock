import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/installer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, bp, rp, third, zip;

void main() {
  testWidgets('两个来源筛选、相同 ID 定位、取消和实际更新覆盖完整交互', (tester) async {
    final temp = Directory.systemTemp.createTempSync('bd-files-ui-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = p.join(temp.path, 'Users', '123', 'games', 'com.mojang');
    final path = p.join(root, 'minecraftWorlds', 'abc');
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsStringSync('mock');
    File(p.join(path, 'levelname.txt')).writeAsStringSync('测试档');
    final layout = Layout.custom(root);
    final prefs = Preferences(p.join(temp.path, 'app'))
      ..account = root
      ..world = path
      ..save();
    final official = manifest(third, false);
    official['header']['name'] = '商城木桌';
    saveJson(
      p.join(layout.store!, 'behavior_packs', 'table', 'manifest.json'),
      official,
    );
    final farm = manifest('66666666-6666-6666-6666-666666666666', false);
    farm['header']['name'] = 'Farming Add-On';
    saveJson(p.join(path, 'behavior_packs', 'farm', 'manifest.json'), farm);
    final data = <String, List<int>>{};
    for (final id in [bp, rp]) {
      final k = id == bp ? Kind.behavior : Kind.resource;
      final doc = manifest(id, id == rp, dep: id == bp ? rp : bp);
      doc['header']['name'] = 'Sample Furniture';
      saveJson(
        p.join(layout.shared, k.folder, 'pack(2)', 'manifest.json'),
        doc,
      );
      doc['header']['version'] = '1.0.11';
      doc['dependencies'][0]['version'] = '1.0.11';
      data['$id/manifest.json'] = utf8.encode(jsonEncode(doc));
    }
    final addon = File(p.join(temp.path, 'demo.mcaddon'))
      ..writeAsBytesSync(zip(data));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 780);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var syncs = 0;
    var catalogVersion = '1.0.3';
    const fourth = '55555555-5555-5555-5555-555555555555';
    const c = MethodChannel('blockdock/windows');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(c, (
      call,
    ) async {
      if (call.method == 'files') return [addon.path];
      if (call.method == 'marketplace') {
        if (call.arguments.first == 'sync') {
          syncs++;
          return jsonEncode({'phase': 'inventory'});
        }
        return jsonEncode({
          'phase': call.arguments.first == 'attach' ? 'cached' : 'done',
          'appId': third,
          'version': '1.26.71',
          'renewable': call.arguments.first == 'attach',
          'name': '模拟账户',
          'cachedAt': 1,
          'purchases': [
            {
              'id': third,
              'type': 'addon',
              'name': '家具建造器',
              'packIds': [rp, bp],
              'packIdentity': [
                {'uuid': bp, 'type': 'behaviorpack', 'version': catalogVersion},
                {'uuid': rp, 'type': 'resourcepack', 'version': catalogVersion},
              ],
              'files': [
                {
                  'url': 'https://xforgeassets002.xboxlive.com/demo.zip',
                  'type': 'resourcebinary',
                },
              ],
            },
            {
              'id': bp,
              'type': 'addon',
              'name': '木桌',
              'packIds': [third],
              'packIdentity': [
                {'uuid': third, 'type': 'behaviorpack', 'version': '1.0.3'},
              ],
              // 同版已安装但无直装文件，行内无需再提示「下载方式」。
              'files': [],
            },
            {
              'id': rp,
              'type': 'addon',
              'name': '灯具',
              'packIds': [fourth],
              'files': [
                {
                  'url': 'https://content2.prod.catalog.playfab.com/demo.zip',
                  'type': 'resourcebinary',
                },
              ],
            },
          ],
        });
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        c,
        null,
      ),
    );
    Future<void> waitFor(String label) async {
      for (var i = 0; i < 110 && find.text(label).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 70)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(label), findsWidgets);
      await tester.pump(const Duration(milliseconds: 380));
    }

    Future<void> tap(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> idle() async {
      for (
        var i = 0;
        i < 120 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      BlockDock(dataHome: prefs.home, contentLength: (_) async => null),
    );
    await waitFor('Sample Furniture');
    await tap('第三方');
    expect(find.text('Farming Add-On'), findsOneWidget);
    expect(find.text('第三方 · 世界内'), findsOneWidget);
    tester.view.physicalSize = const Size(880, 540);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(1240, 780);
    await tester.pumpAndSettle();
    expect(find.text('商城木桌'), findsNothing);
    await tap('官方购买');
    expect(find.text('Farming Add-On'), findsNothing);
    expect(find.text('商城木桌'), findsOneWidget);
    expect(find.text('Sample Furniture'), findsNothing);
    await tap('账户与商店');
    for (
      var i = 0;
      i < 110 && find.text('检查商店下载与世界历史').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 70)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await waitFor('下载并安装');
    expect(find.text('本机详情'), findsNWidgets(2));
    for (final badge in ['第三方已装', '商城已装', '本机未找到', '检查更新', '更新', '下载方式']) {
      expect(find.text(badge), findsNothing);
    }
    expect(find.textContaining('版本相同'), findsNothing);
    expect(find.textContaining('可更新 '), findsNothing);
    expect(find.byTooltip('检查更新'), findsOneWidget);
    await tap('本机详情');
    await tap('版本与重装');
    await waitFor('确认下载并覆盖');
    expect(find.text('版本相同'), findsNWidgets(2));
    await tap('取消');
    await idle();

    Future<void> checkUpdates() async {
      await tester.tap(find.byTooltip('检查更新'));
      await tester.pump();
      await idle();
    }

    await checkUpdates();
    expect(syncs, 1);
    expect(find.text('未发现可用更新'), findsOneWidget);
    expect(find.text('更新'), findsNothing);
    // 在账户页保持打开时，由外部更改模拟的商城包，检查刷新会重新读本机清单。
    official['header']['version'] = '1.0.4';
    saveJson(
      p.join(layout.store!, 'behavior_packs', 'table', 'manifest.json'),
      official,
    );
    catalogVersion = '1.0.11';
    await checkUpdates();
    expect(syncs, 2);
    expect(find.textContaining('本机 v1.0.4'), findsOneWidget);
    expect(find.text('下载方式'), findsNothing);
    expect(find.text('发现 1 项更新'), findsOneWidget);
    expect(find.text('更新'), findsOneWidget);
    expect(find.text('检查更新'), findsNothing);
    expect(find.textContaining('商城 v1.0.11'), findsOneWidget);
    expect(find.text('可更新 1'), findsOneWidget);
    tester.view.physicalSize = const Size(880, 540);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tap('可更新 1');
    expect(find.text('灯具'), findsNothing);
    expect(find.text('木桌'), findsNothing);
    expect(find.text('家具建造器'), findsOneWidget);
    tester.view.physicalSize = const Size(1240, 780);
    await tester.pumpAndSettle();
    await tap('更新');
    await waitFor('确认下载并更新');
    expect(find.textContaining('尚未下载模组'), findsOneWidget);
    expect(find.text('商城版本'), findsNWidgets(2));
    expect(find.text('v1.0.11'), findsNWidgets(2));
    expect(find.text('可升级'), findsNWidgets(2));
    await tap('取消');
    await idle();
    expect(TrashItem.list(layout, prefs), isEmpty);
    expect(
      layout.scan(null, includeStore: false).packs.map((p) => p.version),
      everyElement('1.0.3'),
    );
    await tap('本机已安装 3');
    await tap('第三方 2');
    expect(find.text('Farming Add-On'), findsOneWidget);
    expect(find.text('第三方 · 世界内'), findsOneWidget);
    expect(find.text('Sample Furniture'), findsOneWidget);
    expect(find.text('商城木桌'), findsNothing);
    await tap('官方购买 1');
    expect(find.text('Farming Add-On'), findsNothing);
    expect(find.text('商城木桌'), findsOneWidget);
    tester.view.physicalSize = const Size(880, 540);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tap('返回模组库');
    await tap('全部');
    await tap('安装模组');
    await waitFor('版本对比');
    expect(find.text('更新'), findsOneWidget);
    expect(find.text('覆盖安装'), findsOneWidget);
    await tap('取消');
    await idle();
    expect(TrashItem.list(layout, prefs), isEmpty);
    await tap('安装模组');
    await waitFor('版本对比');
    expect(find.text('当前版本'), findsNWidgets(2));
    expect(find.text('新版本'), findsNWidgets(2));
    expect(find.text('可升级'), findsNWidgets(2));
    expect(find.text('v1.0.11'), findsNWidgets(2));
    await tap('更新');
    await waitFor('确认更新模组？');
    expect(find.text('确认更新'), findsOneWidget);
    expect(TrashItem.list(layout, prefs), isEmpty);
    await tap('取消');
    await idle();
    expect(TrashItem.list(layout, prefs), isEmpty);
    expect(
      layout.scan(null, includeStore: false).packs.map((p) => p.version),
      everyElement('1.0.3'),
    );
    await tap('安装模组');
    await waitFor('版本对比');
    await tap('更新');
    await waitFor('确认更新模组？');
    await tap('确认更新');
    await waitFor('替换完成');
    expect(TrashItem.list(layout, prefs), hasLength(1));
    expect(
      layout.scan(null, includeStore: false).packs.map((x) => x.version),
      everyElement('1.0.11'),
    );
    await tester.tap(find.byTooltip('关闭').last);
    await tester.pumpAndSettle();
    await tap('安装模组');
    await waitFor('版本对比');
    expect(find.textContaining('已是相同版本'), findsOneWidget);
    expect(find.text('版本相同'), findsNWidgets(2));
    await tap('覆盖安装');
    await waitFor('确认覆盖安装？');
    expect(TrashItem.list(layout, prefs), hasLength(1));
    await tap('确认覆盖安装');
    await waitFor('替换完成');
    expect(TrashItem.list(layout, prefs), hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });
}
