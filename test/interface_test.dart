import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, bp, rp, third;

void main() {
  testWidgets('从界面启用配套包、排序、保存预设、隐藏和还原，验证新建窗口', (tester) async {
    final dir = Directory.systemTemp.createTempSync('blockdock-ui-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final root = p.join(dir.path, 'com.mojang');
    final path = p.join(root, 'minecraftWorlds', 'abc');
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsStringSync('fixture');
    File(p.join(path, 'levelname.txt')).writeAsStringSync('测试存档');
    for (final id in [bp, rp, third]) {
      final type = id == rp ? Kind.resource : Kind.behavior;
      final data = manifest(
        id,
        id == rp,
        dep: id == third
            ? null
            : id == bp
            ? rp
            : bp,
      );
      data['header']['name'] = id == bp
          ? 'A 农场'
          : id == rp
          ? 'B 模型'
          : 'C 整理';
      saveJson(p.join(root, type.folder, id, 'manifest.json'), data);
    }
    final prefs = Preferences(p.join(dir.path, 'settings'))
      ..account = root
      ..world = path
      ..save();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 870);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(BlockDock(dataHome: prefs.home));
    for (var i = 0; i < 60 && find.text('测试存档').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('测试存档'), findsNWidgets(2));
    Future<void> press(Finder f) async {
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) => press(find.text(label));
    await tester.tap(find.text('账户与商店'));
    await tester.pump();
    for (
      var i = 0;
      i < 120 && find.text('检查商店下载与世界历史').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('账户官网'), findsOneWidget);
    expect(find.text('查看已拥有'), findsNothing);
    const channel = MethodChannel('blockdock/windows');
    final calls = <MethodCall>[];
    var polls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'marketplace') {
        final op = call.arguments[0];
        if (op == 'logout') return jsonEncode({'phase': 'idle'});
        if (op == 'remember') {
          if (polls >= 2) {
            return jsonEncode({
              'phase': 'error',
              'stage': 'xsts',
              'message': 'Xbox 未签发授权。（HTTP 401）',
              'xerr': 0x8015dc0a,
            });
          }
          return jsonEncode({
            'phase': 'prompt',
            'page': 'link',
            'code': 'LOCALTEST',
          });
        }
        if (polls++ == 0) return jsonEncode({'phase': 'xbox'});
        return jsonEncode({
          'phase': 'done',
          'name': '模拟玩家',
          'purchases': [
            {
              'id': third,
              'name': '模拟云端附加包',
              'creator': '模拟作者',
              'type': 'addon',
              'packIds': [rp, bp],
              'packIdentity': [
                {'uuid': bp, 'type': 'behaviorpack', 'version': '1.0.3'},
                {'uuid': rp, 'type': 'resourcepack', 'version': '1.0.3'},
              ],
            },
            {'id': 'persona', 'name': '模拟装扮', 'type': 'persona', 'packIds': []},
            {
              'id': 'bundle',
              'name': '模拟礼包',
              'type': 'BundleOffer_V2.0',
              'packIds': [],
            },
            {
              'id': 'unknown',
              'name': '版本缺失模组',
              'type': 'addon',
              'packIds': [third],
            },
            {'id': 'unlisted', 'packIds': []},
          ],
        });
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    await tap('账户官网');
    await tap('浏览商城');
    expect(find.byTooltip('清除网页登录数据'), findsNothing);
    expect(calls, hasLength(2));
    expect(calls.map((x) => x.method), everyElement('openBrowser'));
    expect(calls.map((x) => x.arguments), ['microsoft', 'marketplace']);
    await tap('库');
    expect(find.text('配置并登录'), findsOneWidget);
    await tap('配置并登录');
    expect(find.text('应用 ID 从哪里获取？'), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile).last).value,
      isTrue,
    );
    await tester.enterText(find.byType(TextFormField).first, bp);
    await tester.pumpAndSettle();
    await tap('在此电脑记住公开的应用 ID');
    await tap('请求登录代码');
    expect(
      File(p.join(prefs.home, 'public-client-id.txt')).readAsStringSync(),
      bp,
    );
    expect(find.text('LOCALTEST'), findsOneWidget);
    expect(calls.last.arguments[0], 'remember');
    expect(find.textContaining('www.microsoft.com/link'), findsOneWidget);
    await tester.tap(find.text('用默认浏览器验证'));
    await tester.pump();
    expect(calls.last.method, 'openBrowser');
    expect(calls.last.arguments, 'link');
    await tester.pump(const Duration(milliseconds: 580));
    await tester.pump(const Duration(milliseconds: 580));
    await tester.pumpAndSettle();
    expect(find.text('模拟云端附加包'), findsOneWidget);
    expect(find.text('我的库'), findsNWidgets(2));
    expect(find.text('库'), findsOneWidget);
    expect(find.textContaining('权益'), findsNothing);
    expect(find.text('全部'), findsNothing);
    expect(find.text('待核对'), findsNothing);
    expect(find.text('模拟装扮'), findsNothing);
    expect(find.text('模拟礼包'), findsNothing);
    expect(find.text('版本缺失模组'), findsNothing);
    expect(find.text('商品 unlisted'), findsNothing);
    expect(find.text('下载并安装'), findsNothing);
    // 本机已有这一套包，但商城未返回附件，详情保留浏览器和游戏入口。
    expect(find.text('更新'), findsNothing);
    expect(find.text('下载方式'), findsNothing);
    await tap('其它');
    expect(find.text('模拟云端附加包'), findsNothing);
    for (final title in ['商品 unlisted', '模拟装扮', '模拟礼包', '版本缺失模组']) {
      expect(find.text(title), findsOneWidget);
    }
    await tap('本机已有');
    expect(find.text('模拟云端附加包'), findsOneWidget);
    expect(find.text('版本缺失模组'), findsNothing);
    await tap('其它');
    await tap('缺失记录 0');
    await tap('库');
    expect(find.text('模拟云端附加包'), findsOneWidget);
    expect(find.text('模拟装扮'), findsNothing);
    await tap('模组');
    await tap('本机详情');
    await tap('下载方式');
    expect(find.textContaining('没有提供可直接下载'), findsOneWidget);
    expect(calls.where((c) => c.method == 'offerGame'), isEmpty);
    await tap('在浏览器中查看商品');
    expect(calls.last.method, 'offerWeb');
    expect(calls.last.arguments, third);
    await tap('模拟云端附加包');
    await tap('下载方式');
    await tap('在游戏中打开商品');
    expect(calls.last.method, 'offerGame');
    expect(calls.last.arguments, third);
    tester.view.physicalSize = const Size(880, 540);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(1360, 870);
    await tester.pumpAndSettle();
    await tap('退出登录');
    await tap('退出并清除');
    expect(find.text('模拟云端附加包'), findsNothing);
    expect(calls.last.arguments[0], 'logout');
    await tap('配置并登录');
    await tap('请求登录代码');
    expect(find.text('Xbox 商城授权失败（XSTS）'), findsOneWidget);
    expect(find.textContaining('接受最新服务条款'), findsOneWidget);
    expect(find.textContaining('HTTP 401'), findsOneWidget);
    expect(find.text('XErr ${0x8015dc0a}'), findsOneWidget);
    expect(find.text('LOCALTEST'), findsNothing);
    await tap('打开 Xbox 官网');
    expect(calls.last.method, 'openBrowser');
    expect(calls.last.arguments, 'xbox');
    await tap('可恢复 0');
    expect(find.text('没有可恢复的商店模组'), findsOneWidget);
    await tap('缺失记录 0');
    await tap('返回模组库');
    await tap('全部');
    await press(find.byTooltip('设置分类'));
    await tap('工具与装备');
    expect(Preferences.load(prefs.home).categories[bp], '工具与装备');
    await tap('启用');
    expect(find.text('已启用'), findsNWidgets(2));
    await tap('A 农场');
    await tap('模型二');
    await tap('确定');
    await tap('启用');
    await press(find.byTooltip('下移'));
    await tap('存为预设');
    await tester.enterText(find.byType(TextField).last, '农场配置');
    await tester.pumpAndSettle();
    await tap('保存预设');
    final saved = Preferences.load(prefs.home).presets['农场配置']!;
    expect(saved[Kind.behavior].first.id, bp);
    expect(saved.length, 3);
    expect(saved[Kind.resource].single.sub, 'model2');
    await press(find.byTooltip('更多操作'));
    await tap('隐藏模组');
    expect(Preferences.load(prefs.home).hidden, contains(bp));
    expect(find.text('A 农场'), findsNothing);
    await tap('已隐藏 1');
    await press(find.byTooltip('取消隐藏'));
    await tap('返回');
    expect(Preferences.load(prefs.home).hidden, isEmpty);
    await tap('撤销');
    await tap('农场配置');
    expect(find.text('已启用'), findsNWidgets(3));
    await tap('应用到世界');
    await tap('取消');
    expect(World.read(path).config.length, 0);
    await tap('撤销');
    await tap('新建世界');
    expect(find.text('创造'), findsOneWidget);
    await tap('创造');
    await tap('平坦');
    await tap('取消');
    await tap('备份与回收站');
    await tap('完整存档');
    expect(find.text('备份当前世界'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
