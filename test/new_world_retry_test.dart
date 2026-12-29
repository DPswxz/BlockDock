import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/widgets.dart' show DockSwitch;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show rp;

void main() {
  testWidgets('运行中提交后继续编辑，取消缺包确认仍保留设置，重试只创建一个世界', (tester) async {
    final temp = Directory.systemTemp.createTempSync('blockdock-retry-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = p.join(temp.path, 'com.mojang');
    Directory(p.join(root, 'minecraftWorlds')).createSync(recursive: true);
    final layout = Layout.custom(root);
    final preset = StackSet();
    preset[Kind.resource].add(
      Ref({
        'pack_id': rp,
        'version': [1, 0, 3],
      }),
    );
    final prefs = Preferences(p.join(temp.path, 'settings'))
      ..account = root
      ..presets['缺包预设'] = preset
      ..save();
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 960);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> waitFor(String label) async {
      final target = find.textContaining(label);
      for (var i = 0; i < 100 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(target, findsWidgets);
      await tester.pumpAndSettle();
    }

    Future<void> press(String label) async {
      await tester.tap(find.text(label).hitTestable().last);
      await tester.pumpAndSettle();
    }

    Finder dialog(Finder item) =>
        find.descendant(of: find.byType(Dialog), matching: item);
    final presets = dialog(find.byType(DropdownButtonFormField<String>));
    void expectDraft() {
      expect(find.byType(Dialog), findsOneWidget);
      expect(dialog(find.text('林中营地')), findsOneWidget);
      expect(dialog(find.text('-42')), findsOneWidget);
      final toggle = dialog(find.byType(DockSwitch));
      expect(tester.widget<DockSwitch>(toggle).value, isTrue);
      expect(tester.state<FormFieldState<String>>(presets).value, '缺包预设');
      expect(Directory(layout.worlds).listSync(), isEmpty);
    }

    var running = false;
    final requests = <String>[];
    await tester.pumpWidget(
      BlockDock(
        dataHome: prefs.home,
        isGameRunning: () => running,
        sendWorldImport: (path) {
          requests.add(path);
          return requests.length > 1;
        },
      ),
    );
    await waitFor('还没有本地存档');
    await press('新建世界');
    await tester.enterText(dialog(find.byType(TextField)).first, '林中营地');
    await tester.enterText(dialog(find.byType(TextField)).last, '-42');
    await press('困难');
    await press('平坦');
    await press('无敌模式');
    await tester.tap(presets);
    await tester.pumpAndSettle();
    await press('缺包预设');

    running = true;
    await tester.tap(find.text('创建世界'));
    await waitFor('请先保存并退出基岩版游戏');
    await press('继续');
    expectDraft();
    expect(requests, isEmpty);

    // 模拟系统未接收和已接收导入请求，均不调用游戏，也不写游戏目录。
    for (final title in ['请手动导入世界', '已请求游戏导入']) {
      await press('创建世界');
      await tester.tap(find.text('交给游戏导入'));
      await waitFor('部分预设内容无法带入新世界');
      await tester.tap(find.text('不使用预设').hitTestable().last);
      await waitFor(title);
      expect(File(requests.last).existsSync(), isTrue);
      expect(p.dirname(requests.last), p.join(prefs.home, 'world-imports'));
      expect(find.text('完成并刷新'), findsOneWidget);
      await press('继续');
      expectDraft();
    }
    expect(requests.toSet(), hasLength(2));

    running = false;
    await tester.tap(find.text('创建世界'));
    await waitFor('部分预设内容无法带入新世界');
    await press('取消');
    expectDraft();

    await tester.tap(find.text('创建世界'));
    await waitFor('部分预设内容无法带入新世界');
    await tester.tap(find.text('不使用预设').hitTestable().last);
    await waitFor('已创建「林中营地」');
    final world = layout.listWorlds().single;
    expect(world.name, '林中营地');
    expect(world.config.length, 0);
    expect(
      Directory(p.join(world.path, Kind.behavior.folder)).existsSync(),
      isFalse,
    );
    final level = latin1.decode(
      File(p.join(world.path, 'level.dat')).readAsBytesSync(),
    );
    expect(level, contains('RandomSeed\xd6\xff\xff\xff\xff\xff\xff\xff'));
    expect(level, contains('Difficulty\x03\x00\x00\x00'));
    expect(level, contains('Generator\x02\x00\x00\x00'));
    expect(level, contains('commandsEnabled\x01'));
    expect(level, contains('cheatsEnabled\x01'));
    await tester.pumpWidget(const SizedBox());
  });
}
