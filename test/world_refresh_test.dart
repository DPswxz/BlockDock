import 'dart:io';

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/widgets.dart' show art;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, rp;

void main() {
  test('同路径的世界图标被游戏覆盖后，重新扫描使用新的图片缓存键', () {
    final dir = Directory.systemTemp.createTempSync('blockdock-cover-');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'level.dat')).writeAsStringSync('fixture');
    final icon = File(p.join(dir.path, 'world_icon.jpeg'))..createSync();
    ImageProvider thumbnail() {
      final w = World.read(dir.path);
      final clip =
          art(w.icon, 38, world: true, modified: w.iconModified) as ClipRRect;
      return (clip.child! as Image).image;
    }

    final first = thumbnail();
    expect(thumbnail(), first);
    icon.setLastModifiedSync(
      icon.lastModifiedSync().add(const Duration(minutes: 1)),
    );
    expect(thumbnail(), isNot(first));
  });

  testWidgets('刷新世界列表读取新增、移走和改名的存档，保留所选世界和未应用的调整', (tester) async {
    final temp = Directory.systemTemp.createTempSync('blockdock-refresh-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = p.join(temp.path, 'com.mojang');
    String addWorld(String id, String name) {
      final path = p.join(root, 'minecraftWorlds', id);
      Directory(path).createSync(recursive: true);
      File(p.join(path, 'level.dat')).writeAsStringSync('fixture');
      File(p.join(path, 'levelname.txt')).writeAsStringSync(name);
      return path;
    }

    final current = addWorld('current', '当前存档');
    final old = addWorld('old', '旧存档');
    saveJson(
      p.join(root, Kind.resource.folder, rp, 'manifest.json'),
      manifest(rp, true),
    );
    final prefs = Preferences(p.join(temp.path, 'settings'))
      ..account = root
      ..world = current
      ..save();
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 870);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> waitFor(String label) async {
      final target = find.text(label);
      for (var i = 0; i < 100 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        if (label != '操作未完成') expect(find.text('操作未完成'), findsNothing);
      }
      expect(target, findsWidgets);
    }

    await tester.pumpWidget(BlockDock(dataHome: prefs.home));
    await waitFor('旧存档');
    await tester.pumpAndSettle();
    final refresh = find.byTooltip('刷新世界列表');
    final add = find.byTooltip('离线新建世界');
    expect(
      tester.getRect(refresh).right,
      lessThanOrEqualTo(tester.getRect(add).left),
    );
    expect(tester.getCenter(refresh).dy, tester.getCenter(add).dy);
    await tester.tap(find.text('启用'));
    await tester.pumpAndSettle();
    expect(find.text('撤销'), findsOneWidget);

    Directory(old).renameSync(p.join(temp.path, 'archived'));
    File(p.join(current, 'levelname.txt')).writeAsStringSync('改名存档');
    addWorld('new', '新增存档');
    await tester.tap(refresh);
    await waitFor('世界列表已刷新');
    expect(find.text('旧存档'), findsNothing);
    expect(find.text('当前存档'), findsNothing);
    expect(find.text('改名存档'), findsNWidgets(2));
    expect(find.text('新增存档'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);
    expect(World.read(current).config.length, 0);
    saveJson(p.join(current, Kind.resource.file), [
      {
        'pack_id': rp,
        'version': [1, 0, 3],
        'subpack': 'model2',
      },
    ]);
    await tester.tap(refresh);
    await waitFor('操作未完成');
    expect(find.textContaining('请先将当前调整保存为预设'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);
    expect(World.read(current).config[Kind.resource].single.sub, 'model2');
    await tester.pumpWidget(const SizedBox());
  });
}
