import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/widgets.dart' show DockSwitch;
import 'package:bedrock_manager/world_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third, manifest;

void main() {
  testWidgets('从预设详情新建世界时预选对应模板和预设，保留两个模板包', (tester) async {
    final temp = Directory.systemTemp.createTempSync('blockdock-template-ui-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final users = p.join(temp.path, 'Minecraft Bedrock', 'Users');
    final account = p.join(users, '123', 'games', 'com.mojang');
    Directory(p.join(account, 'minecraftWorlds')).createSync(recursive: true);
    final layout = Layout.custom(account);
    final root = p.join(layout.store!, 'world_templates', 'random');
    const title = 'Better on Bedrock v1.2.2';
    const presetName = '冒险搭配';
    const worldName = '新冒险';
    saveJson(p.join(root, 'manifest.json'), {
      'format_version': 2,
      'header': {
        'name': title,
        'uuid': third,
        'version': [1, 0, 3],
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
    final preset = StackSet();
    for (final kind in Kind.values) {
      final resource = kind == Kind.resource;
      final id = resource ? rp : bp;
      final dir = p.join(root, kind.folder, id);
      final data = manifest(id, resource, dep: resource ? bp : rp);
      data['header']['name'] = title;
      data['header']['pack_scope'] = 'world';
      saveJson(p.join(dir, 'manifest.json'), data);
      final ref = Pack.read(dir, kind, Source.template).ref;
      saveJson(p.join(root, kind.file), [ref.data]);
      preset[kind].add(resource ? ref.withSub('model2') : ref);
    }
    final prefs = Preferences(p.join(temp.path, 'settings'))
      ..account = account
      ..presets[presetName] = preset
      ..save();

    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Finder dialog(Finder item) =>
        find.descendant(of: find.byType(Dialog), matching: item);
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

    await tester.pumpWidget(BlockDock(dataHome: prefs.home));
    await waitFor(find.text(presetName).hitTestable());
    await tester.tap(find.text(presetName));
    await waitFor(dialog(find.text('预设详情 $presetName')));
    await tester.pumpAndSettle();
    expect(dialog(find.text('匹配模板 $title')), findsOneWidget);
    final config = tester.widget<Text>(dialog(find.text('v1.0.3  配置 模型二')));
    expect(config.maxLines, isNull, reason: '预设详情应完整显示较长的配置');
    await tester.tap(dialog(find.text('新建世界')));
    final templates = dialog(
      find.byType(DropdownButtonFormField<WorldTemplate>),
    );
    final presets = dialog(find.byType(DropdownButtonFormField<String>));
    await waitFor(templates);
    await tester.pumpAndSettle();
    expect(tester.getCenter(templates).dy, tester.getCenter(presets).dy);
    expect(
      tester.getCenter(dialog(find.text('游戏模式'))).dy,
      tester.getCenter(dialog(find.text('难度'))).dy,
    );
    final chosen = tester.state<FormFieldState<WorldTemplate>>(templates).value;
    expect(chosen?.id, third);
    expect(chosen?.title, title);
    expect(tester.state<FormFieldState<String>>(presets).value, presetName);
    expect(dialog(find.text('地形')), findsNothing);
    expect(dialog(find.text('平坦')), findsNothing);
    final toggle = dialog(find.byType(DockSwitch));
    await tester.tap(dialog(find.text('创造')));
    await tester.pumpAndSettle();
    expect(tester.widget<DockSwitch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<DockSwitch>(toggle).value, isFalse);
    await tester.enterText(dialog(find.byType(TextField)).first, worldName);
    await tester.tap(dialog(find.text('创建世界')));
    await waitFor(find.textContaining('已创建「$worldName」'));

    final world = layout.listWorlds().single;
    expect(world.name, worldName);
    expect(world.metadata.templateId, third);
    expect(world.config.same(preset), isTrue);
    expect(
      Directory(p.join(world.path, Kind.behavior.folder)).existsSync(),
      isFalse,
    );
    final level = latin1.decode(
      File(p.join(world.path, 'level.dat')).readAsBytesSync(),
    );
    expect(level, contains('GameType\x01\x00\x00\x00'));
    expect(level, contains('commandsEnabled\x00'));
    expect(level, contains('cheatsEnabled\x00'));
    final library = layout.scan(world);
    for (final kind in Kind.values) {
      expect(
        library.lookup(kind, world.config[kind].single).source,
        Source.template,
      );
    }
    expect(
      Preferences.load(prefs.home).presets[presetName]!.same(preset),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
