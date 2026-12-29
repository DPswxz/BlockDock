import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, manifest, zip;

void main() {
  testWidgets('混合商品跳过两个皮肤附件，新装、升级、覆盖仅在确认后下载，清单不符不覆盖', (tester) async {
    final temp = Directory.systemTemp.createTempSync('bd-catalog-ui-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = p.join(temp.path, 'Users', '001', 'games', 'com.mojang');
    final path = p.join(root, 'minecraftWorlds', 'demo');
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsStringSync('fixture');
    File(p.join(path, 'levelname.txt')).writeAsStringSync('示例存档');
    final layout = Layout.custom(root);
    Directory(layout.store!).createSync();
    final prefs = Preferences(p.join(temp.path, 'settings'))
      ..account = root
      ..world = path
      ..save();
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 780);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var longList = false;
    var queries = 0;
    var length = 59436530;
    var listed = '1.0.19', actual = '1.0.19';
    const host = 'https://content2.prod.catalog.playfab.com';
    final downloads = <String>[];
    Json file(String name, String type, {bool optimized = false}) => {
      'url': '$host/$name.zip',
      'type': type,
      if (optimized) 'optimizedFor': '1.26.60',
    };
    const c = MethodChannel('blockdock/windows');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(c, (
      call,
    ) async {
      if (call.method != 'marketplace') return null;
      if (call.arguments.first == 'renewSession') {
        return jsonEncode({'phase': 'ready', 'saved': true, 'renewable': true});
      }
      if (['sync', 'check', 'renew'].contains(call.arguments.first)) queries++;
      final attach = call.arguments.first == 'attach';
      return jsonEncode({
        'phase': attach ? 'cached' : 'done',
        'appId': third,
        'version': '1.26.71',
        'renewable': attach,
        'name': '模拟账户',
        'cachedAt': 1,
        'purchases': [
          if (longList)
            for (var i = 1; i <= 40; i++)
              {
                'id':
                    '11111111-2222-3333-4444-${i.toString().padLeft(12, '0')}',
                'type': 'addon',
                'name': '附加测试包 ${i.toString().padLeft(2, '0')}',
                'packIds': [
                  '11111111-2222-3333-5555-${i.toString().padLeft(12, '0')}',
                ],
              },
          {
            'id': third,
            'type': 'resourcepack',
            'name': '模拟视觉包 2.2',
            'packIds': [bp, rp],
            'packIdentity': [
              {'uuid': bp, 'type': 'skinpack', 'version': listed},
              {'uuid': rp, 'type': 'resourcepack', 'version': listed},
            ],
            'files': [
              file('base', 'resourcebinary'),
              file('skins', 'skinbinary'),
              file('opt', 'resourcebinary', optimized: true),
              file('skins-opt', 'skinbinary', optimized: true),
              file('preview', 'previewvideo'),
            ],
          },
        ],
      });
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        c,
        null,
      ),
    );
    await tester.pumpWidget(
      BlockDock(
        dataHome: prefs.home,
        contentLength: (uri) async {
          expect(uri.path, '/opt.zip');
          return length;
        },
        fetchContent: (uri) async {
          downloads.add(uri.path);
          final doc = manifest(rp, true);
          doc['header']['version'] = actual;
          doc['header']['name'] = '模拟视觉包';
          final bytes = zip({
            'inner.zip': zip({
              'manifest.json': utf8.encode(jsonEncode(doc)),
              'contents.json': [1, 2],
              'signatures.json': [3, 4],
            }),
          });
          return (
            status: 200,
            length: bytes.length,
            bytes: Stream.value(bytes),
          );
        },
      ),
    );
    Future<void> waitFor(String label, {bool notice = false}) async {
      // 成功提示只显示，不应接收点击。其余控件仍等待可操作。
      final target = notice ? find.text(label) : find.text(label).hitTestable();
      for (var n = 0; n < 145 && target.evaluate().isEmpty; n++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 55)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(target, findsWidgets, reason: '当前界面应显示 $label');
      if (notice) expect(target.hitTestable(), findsNothing);
      await tester.pump(const Duration(milliseconds: 350));
    }

    Future<void> tap(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 380));
    }

    Future<void> refresh() async {
      await tester.tap(find.byTooltip('刷新本机文件、同步库并检查更新'));
      await tester.pump();
      await waitFor('更新');
    }

    await waitFor('示例存档');
    await tap('账户与商店');
    await waitFor('下载并安装');
    // 外部装入和移除模组。切回窗口不刷新，点侧栏只更新本机文件。
    expect(queries, 1);
    void switchWindow(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    switchWindow(AppLifecycleState.inactive);
    final fromGame = manifest(rp, true);
    fromGame['header']['name'] = '游戏写入的模拟包';
    fromGame['header']['version'] = listed;
    final gameManifest = p.join(
      layout.store!,
      'resource_packs',
      'demo',
      'manifest.json',
    );
    saveJson(gameManifest, fromGame);
    switchWindow(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('下载并安装'), findsOneWidget);
    expect(find.text('本机详情'), findsNothing);
    await tap('账户与商店');
    await waitFor('本机详情');
    expect(queries, 1);
    expect(find.text('下载并安装'), findsNothing);
    expect(downloads, isEmpty);
    switchWindow(AppLifecycleState.inactive);
    File(gameManifest).deleteSync();
    switchWindow(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('本机详情'), findsOneWidget);
    expect(find.text('下载并安装'), findsNothing);
    await tap('账户与商店');
    await waitFor('下载并安装');
    expect(queries, 1);
    expect(find.text('本机详情'), findsNothing);
    expect(downloads, isEmpty);
    await tap('下载并安装');
    await waitFor('确认下载并安装');
    expect(find.textContaining('附带的皮肤包'), findsOneWidget);
    expect(find.text('v1.0.19'), findsOneWidget);
    expect(find.textContaining('预计下载 56.7 MB'), findsOneWidget);
    expect(downloads, isEmpty);
    await tap('取消');
    expect(downloads, isEmpty);
    expect(layout.scan(null).packs, isEmpty);
    length = 1024 * 1024 * 1024 + 1;
    await tap('下载并安装');
    await waitFor('确认下载并安装');
    await tap('确认下载并安装');
    await waitFor('未开始下载');
    expect(downloads, isEmpty);
    await tester.tap(find.byTooltip('关闭').last);
    await tester.pumpAndSettle();
    length = 59436530;
    await tap('下载并安装');
    await waitFor('确认下载并安装');
    await tap('确认下载并安装');
    await waitFor('本机详情');
    expect(downloads, ['/opt.zip']);
    expect(layout.scan(null).packs.single.version, '1.0.19');
    expect(find.text('下载方式'), findsNothing);
    expect(find.text('更新'), findsNothing);
    expect(World.read(path).config.length, 0);

    saveJson(p.join(path, Kind.resource.file), [
      {
        'pack_id': rp,
        'version': [1, 0, 19],
      },
    ]);
    listed = '1.0.20';
    actual = listed;
    await refresh();
    await tap('更新');
    await waitFor('确认下载并更新');
    expect(find.textContaining('使用中的世界  ·  示例存档'), findsOneWidget);
    expect(downloads, hasLength(1));
    await tap('确认下载并更新');
    await waitFor('「模拟视觉包 2.2」已更新', notice: true);
    expect(downloads, hasLength(2));
    expect(layout.scan(null).packs.single.version, listed);
    expect(World.read(path).config[Kind.resource].single.version, listed);
    expect(TrashItem.list(layout, prefs), hasLength(1));
    expect(find.text('确认更新模组？'), findsNothing);
    await tap('本机详情');
    await tap('版本与重装');
    await waitFor('确认从缓存覆盖');
    expect(find.textContaining('本次下载 0 B'), findsOneWidget);
    expect(downloads, hasLength(2));
    await tap('确认从缓存覆盖');
    await waitFor('「模拟视觉包 2.2」已安装', notice: true);
    expect(TrashItem.list(layout, prefs), hasLength(2));
    expect(downloads, hasLength(2));

    listed = '1.0.21';
    await refresh();
    await tap('更新');
    await waitFor('确认下载并更新');
    await tap('确认下载并更新');
    await waitFor('安装未完成');
    expect(find.textContaining('实际版本 v1.0.20'), findsOneWidget);
    expect(find.text('下载方式'), findsNothing);
    expect(downloads, List.filled(3, '/opt.zip'));
    await tap('重试安装');
    await waitFor('确认从缓存更新');
    expect(find.textContaining('本次下载 0 B'), findsOneWidget);
    await tap('确认从缓存更新');
    await waitFor('安装未完成');
    expect(downloads, List.filled(3, '/opt.zip'));
    await tap('重试安装');
    await waitFor('确认从缓存更新');
    await tap('重新下载');
    await waitFor('确认下载并更新');
    expect(downloads, hasLength(3));
    await tap('取消');
    await tester.tap(find.byTooltip('下载缓存'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 个文件'), findsOneWidget);
    await tap('清空缓存');
    await tap('确认清空');
    await waitFor('已清空下载缓存', notice: true);
    expect(layout.scan(null).packs.single.version, '1.0.20');
    expect(TrashItem.list(layout, prefs), hasLength(2));
    expect(
      Directory(layout.store!)
          .listSync()
          .where((e) => p.basename(e.path).startsWith('.blockdock-')),
      isEmpty,
    );
    // 安装、重试和刷新后，长列表仍应能滚动并响应切换。
    longList = true;
    await refresh();
    await waitFor('附加测试包 01');
    await tester.drag(find.text('附加测试包 01'), const Offset(0, -520));
    await tester.pumpAndSettle();
    expect(find.text('附加测试包 01').hitTestable(), findsNothing);
    expect(find.textContaining('附加测试包').hitTestable(), findsWidgets);
    await tap('其它');
    expect(find.textContaining('附加测试包'), findsNothing);
    await tap('模组');
    tester.view.physicalSize = const Size(880, 540);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tap('简体中文');
    await tap('日本語');
    await tester.pumpAndSettle();
    expect(find.text('マイライブラリ 41'), findsOneWidget);
    expect(find.text('再読み込み').hitTestable(), findsOneWidget);
    expect(find.text('ログアウト').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap('日本語');
    await tap('English');
    await tester.pumpAndSettle();
    expect(find.text('My Library 41'), findsOneWidget);
    expect(find.text('Refresh').hitTestable(), findsOneWidget);
    expect(find.text('Sign out').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(downloads, hasLength(3));
    await tester.pumpWidget(const SizedBox());
  });
}
