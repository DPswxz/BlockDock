import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/widgets.dart' show DockSwitch;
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
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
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
    for (final size in [const Size(880, 540), const Size(1360, 870)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(find.textContaining('  已连接'), findsNothing);
      expect(find.byTooltip('重新扫描游戏文件'), findsNothing);
      expect(find.text('游戏目录').hitTestable(), findsOneWidget);
      expect(find.byTooltip('界面语言').hitTestable(), findsOneWidget);
      final resourceCount = tester.getRect(find.text('0 资源包'));
      final behaviorCount = tester.getRect(find.text('0 行为包'));
      expect(resourceCount.right, lessThan(behaviorCount.left));
      expect(resourceCount.top, behaviorCount.top);
      final resources = tester.getRect(find.byTooltip('按资源包顺序显示'));
      final behaviors = tester.getRect(find.byTooltip('按行为包顺序显示'));
      expect(resources.right, lessThan(behaviors.left));
      expect(resources.top, behaviors.top);
      expect(
        resources.left,
        greaterThan(tester.getCenter(find.text('安装模组')).dx),
      );
      final menu = find.byTooltip('更多安装方式');
      final header = find.ancestor(of: menu, matching: find.byType(Row)).first;
      expect(
        tester.getRect(menu).right,
        closeTo(tester.getRect(header).right, 0.1),
      );
      expect(
        tester.getCenter(find.text('安装模组')).dx,
        lessThan(tester.getCenter(menu).dx),
      );
    }
    Future<void> press(Finder f) async {
      await tester.tap(f.first);
      await tester.pumpAndSettle();
    }

    Future<void> tap(String label) => press(find.text(label));
    Future<void> waitForShelf() async {
      await tester.pump();
      for (
        var i = 0;
        i < 120 && find.text('刷新模组列表').evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('账户与商店'));
    await waitForShelf();
    expect(find.text('账户官网'), findsNothing);
    expect(find.text('退出登录'), findsNothing);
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
    expect(find.byTooltip('使用默认浏览器打开 dpswxz.com/bedrock'), findsOneWidget);
    await tap('浏览商城');
    expect(find.byTooltip('清除网页登录数据'), findsNothing);
    expect(calls.single.method, 'openBrowser');
    expect(calls.single.arguments, 'marketplace');
    expect(find.text('我的库'), findsOneWidget);
    expect(find.textContaining('可恢复'), findsNothing);
    expect(find.textContaining('缺失记录'), findsNothing);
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
    expect(find.text('我的库 1'), findsOneWidget);
    expect(find.text('库'), findsNothing);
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
    await tap('已安装');
    expect(find.text('模拟云端附加包'), findsOneWidget);
    expect(find.text('版本缺失模组'), findsNothing);
    await tap('其它');
    await tap('已安装 2');
    await tester.tap(find.text('我的库 1'));
    await waitForShelf();
    expect(
      calls.where((c) => c.method == 'marketplace' && c.arguments[0] == 'sync'),
      isEmpty,
    );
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
    await tap('取消');
    expect(find.text('退出登录'), findsOneWidget);
    expect(calls.last.method, 'offerGame');
    await tap('退出登录');
    await tap('退出并清除');
    expect(find.text('退出登录'), findsNothing);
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
    await tap('已安装 2');
    expect(find.text('A 农场'), findsOneWidget);
    expect(find.text('C 整理'), findsOneWidget);
    await tap('返回模组库');
    await tap('全部');
    await press(find.byTooltip('设置分类'));
    await tap('工具与装备');
    expect(Preferences.load(prefs.home).categories[bp], '工具与装备');
    await tap('启用');
    expect(find.text('已启用'), findsNWidgets(2));
    final resourceText = find.textContaining('资源包 ');
    final sizes = find
        .ancestor(of: resourceText, matching: find.byType(Row))
        .first;
    final resourceSize = tester.getRect(resourceText);
    final behaviorSize = tester.getRect(
      find.descendant(of: sizes, matching: find.textContaining('行为包 ')),
    );
    expect(resourceSize.right, lessThan(behaviorSize.left));
    expect(resourceSize.top, closeTo(behaviorSize.top, 0.1));
    await tap('A 农场');
    expect(
      tester.getCenter(find.byTooltip('打开资源包目录')).dy,
      lessThan(tester.getCenter(find.byTooltip('打开行为包目录')).dy),
    );
    await tap('模型二');
    await tap('确定');
    await tap('启用');
    expect(find.byTooltip('下移'), findsOneWidget);
    await press(find.byTooltip('按行为包顺序显示'));
    expect(find.byTooltip('下移'), findsNWidgets(2));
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
    Finder inPreview(Finder f) =>
        find.descendant(of: find.byType(Dialog), matching: f);
    expect(inPreview(find.text('预设详情 农场配置')), findsOneWidget);
    expect(inPreview(find.text('B 模型')), findsOneWidget);
    expect(inPreview(find.text('v1.0.3  配置 模型二')), findsOneWidget);
    expect(inPreview(find.textContaining(RegExp('外部|市场|子包|·'))), findsNothing);
    await press(inPreview(find.text('行为包')));
    expect(inPreview(find.text('v1.0.3')), findsNWidgets(2));
    expect(
      tester.getTopLeft(inPreview(find.text('A 农场'))).dy,
      lessThan(tester.getTopLeft(inPreview(find.text('C 整理'))).dy),
    );
    await tap('取消');
    expect(find.text('0 资源包'), findsOneWidget);
    expect(find.text('0 行为包'), findsOneWidget);
    expect(find.text('撤销'), findsNothing);
    await tap('农场配置');
    await tap('载入预设');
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

  testWidgets('新建世界使用原生作弊设置，保持已安装的市场预设和包顺序', (tester) async {
    final dir = Directory.systemTemp.createTempSync('blockdock-create-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final users = p.join(dir.path, 'Minecraft Bedrock', 'Users');
    final account = p.join(users, '123', 'games', 'com.mojang');
    Directory(p.join(account, 'minecraftWorlds')).createSync(recursive: true);
    final layout = Layout.custom(account);
    final preset = StackSet();
    for (final kind in Kind.values) {
      final resource = kind == Kind.resource;
      final id = resource ? rp : bp;
      final folder = p.join(layout.store!, kind.folder, id);
      final data = manifest(id, resource, dep: resource ? bp : rp);
      data['header']['pack_scope'] = 'world';
      saveJson(p.join(folder, 'manifest.json'), data);
      saveJson(p.join(folder, 'contents.json'), {});
      final ref = Pack.read(folder, kind, Source.market).ref;
      preset[kind].add(resource ? ref.withSub('model2') : ref);
    }
    final shared = p.join(layout.shared, 'resource_packs', 'extra');
    saveJson(p.join(shared, 'manifest.json'), manifest(third, true));
    preset[Kind.resource].add(
      Pack.read(shared, Kind.resource, Source.local).ref,
    );
    final prefs = Preferences(p.join(dir.path, 'settings'))
      ..account = account
      ..presets['商城搭配'] = preset
      ..save();

    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> waitFor(Finder target) async {
      for (var i = 0; i < 120 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('部分预设内容无法带入新世界'), findsNothing);
        expect(find.text('操作未完成'), findsNothing);
      }
      expect(target, findsWidgets);
    }

    Future<void> press(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(BlockDock(dataHome: prefs.home));
    await waitFor(find.text('还没有本地存档'));
    await press(find.text('新建世界'));
    Finder dialog(Finder item) =>
        find.descendant(of: find.byType(Dialog), matching: item);
    expect(find.text('显示坐标'), findsNothing);
    expect(dialog(find.text('无敌模式')), findsOneWidget);
    expect(dialog(find.text('使用作弊设置自定义游戏')), findsOneWidget);
    final toggle = dialog(find.byType(DockSwitch));
    final warning = dialog(find.text('开启后会禁用本世界的成就。'));
    expect(tester.widget<DockSwitch>(toggle).value, isFalse);
    expect(warning, findsNothing);
    expect(
      tester.getCenter(dialog(find.text('游戏模式'))).dy,
      tester.getCenter(dialog(find.text('难度'))).dy,
    );
    expect(dialog(find.text('留空随机')), findsOneWidget);
    expect(dialog(find.textContaining('支持负数')), findsNothing);
    expect(dialog(find.textContaining('26.10')), findsNothing);
    await press(dialog(find.text('创造')));
    expect(tester.widget<DockSwitch>(toggle).value, isTrue);
    expect(warning, findsOneWidget);
    await press(dialog(find.text('生存')));
    expect(tester.widget<DockSwitch>(toggle).value, isFalse);
    expect(warning, findsNothing);
    await press(toggle);
    expect(tester.widget<DockSwitch>(toggle).value, isTrue);
    await press(toggle);
    expect(tester.widget<DockSwitch>(toggle).value, isFalse);
    await tester.enterText(dialog(find.byType(TextField)).first, '保护测试');
    await press(dialog(find.byType(DropdownButtonFormField<String>)));
    await press(find.text('商城搭配').hitTestable().last);
    await press(dialog(find.text('无敌模式')));
    expect(tester.widget<DockSwitch>(toggle).value, isTrue);
    expect(warning, findsOneWidget);
    expect(dialog(find.textContaining('26.10')), findsNothing);
    await tester.tap(dialog(find.text('创建世界')));
    await waitFor(find.textContaining('已创建「保护测试」'));

    final world = layout.listWorlds().single;
    expect(world.name, '保护测试');
    expect(world.config.same(preset), isTrue);
    expect(
      Directory(p.join(world.path, Kind.behavior.folder)).existsSync(),
      isFalse,
    );
    final level = latin1.decode(
      File(p.join(world.path, 'level.dat')).readAsBytesSync(),
    );
    expect(level, contains('GameType\x00\x00\x00\x00'));
    expect(level, contains('commandsEnabled\x01'));
    expect(level, contains('cheatsEnabled\x01'));
    final library = layout.scan(world);
    expect(
      library.lookup(Kind.resource, world.config[Kind.resource].first).source,
      Source.market,
    );
    expect(
      library.lookup(Kind.behavior, world.config[Kind.behavior].single).source,
      Source.market,
    );
    expect(Preferences.load(prefs.home).presets['商城搭配']!.same(preset), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('载入顺序按类别独立拖动，移出时同时停用配套包并保留文件', (tester) async {
    final dir = Directory.systemTemp.createTempSync('blockdock-order-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final root = p.join(dir.path, 'com.mojang');
    final path = p.join(root, 'minecraftWorlds', 'abc');
    Directory(path).createSync(recursive: true);
    File(p.join(path, 'level.dat')).writeAsStringSync('fixture');
    File(p.join(path, 'levelname.txt')).writeAsStringSync('排序测试');
    final config = StackSet();
    final files = <File>[];
    for (final (i, label) in ['甲', '乙', '丙'].indexed) {
      String id(int x) => 'aaaaaaaa-0000-0000-0000-00000000000$x';
      for (final k in Kind.values) {
        final index = 2 * i + k.index;
        final data = manifest(
          id(index),
          k == Kind.resource,
          dep: id(index ^ 1),
        );
        data['header']['name'] = label;
        final file = File(p.join(root, k.folder, id(index), 'manifest.json'));
        saveJson(file.path, data);
        files.add(file);
        config[k].add(Ref({'pack_id': id(index), 'version': '1.0.3'}));
      }
    }
    config.move(Kind.behavior, 0, 2);
    for (final k in Kind.values) {
      saveJson(p.join(path, k.file), config.encode(k));
    }
    final prefs = Preferences(p.join(dir.path, 'settings'))
      ..account = root
      ..world = path
      ..save();
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 870);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(BlockDock(dataHome: prefs.home));
    for (var i = 0; i < 90 && find.text('排序测试').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    final list = find.byType(ReorderableListView);
    Finder inside(Finder item) => find.descendant(of: list, matching: item);
    Future<void> press(Finder f) async {
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    void checkOrder(String expected) {
      expect(inside(find.textContaining('双包')), findsNothing);
      expect(
        inside(find.textContaining(RegExp(r'^外部  .+'))),
        findsNWidgets(expected.length),
      );
      final names = inside(
        find.byWidgetPredicate(
          (widget) => widget is Text && ['甲', '乙', '丙'].contains(widget.data),
        ),
      );
      expect(
        tester.widgetList<Text>(names).map((t) => t.data).join(),
        expected,
      );
    }

    await tester.pumpAndSettle();
    for (final old in ['拖动整套排序', '双包联动', '顺序不同', '一键对齐']) {
      expect(find.textContaining(old), findsNothing);
    }
    checkOrder('甲乙丙');
    expect(
      tester.getRect(find.text('3 资源包')).right,
      lessThan(tester.getRect(find.text('3 行为包')).left),
    );
    final resources = find.byTooltip('按资源包顺序显示');
    final behaviors = find.byTooltip('按行为包顺序显示');
    await press(behaviors);
    checkOrder('乙丙甲');
    expect(find.text('撤销'), findsNothing);
    await press(resources);
    await press(inside(find.byTooltip('下移')).first);
    checkOrder('乙甲丙');
    await press(behaviors);
    checkOrder('乙丙甲');
    final handle = inside(find.byType(ReorderableDragStartListener)).first;
    final drag = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    await drag.moveBy(const Offset(0, 24));
    await tester.pump();
    await drag.moveBy(const Offset(0, 112));
    await tester.pump(const Duration(milliseconds: 350));
    await drag.up();
    await tester.pumpAndSettle();
    checkOrder('丙甲乙');
    await press(resources);
    checkOrder('乙甲丙');
    await press(inside(find.byTooltip('整套停用')).first);
    checkOrder('甲丙');
    await press(behaviors);
    checkOrder('丙甲');
    await press(find.text('撤销'));
    checkOrder('乙丙甲');
    await press(resources);
    checkOrder('甲乙丙');
    expect(World.read(path).config.same(config), isTrue);
    expect(files.every((f) => f.existsSync()), isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
