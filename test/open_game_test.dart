import 'dart:io';

import 'package:bedrock_manager/i18n.dart';
import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/model.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/widgets.dart' show Tap;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, rp;

void main() {
  for (final language in languageNames.keys) {
    testWidgets('打开游戏位于应用右侧且更窄，启动不写入世界或丢失草稿 ($language)', (tester) async {
      final temp = Directory.systemTemp.createTempSync('blockdock-launch-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final root = p.join(temp.path, 'com.mojang');
      final world = p.join(root, 'minecraftWorlds', 'demo');
      Directory(world).createSync(recursive: true);
      File(p.join(world, 'level.dat')).writeAsStringSync('fixture');
      File(p.join(world, 'levelname.txt')).writeAsStringSync('Demo');
      saveJson(
        p.join(root, Kind.resource.folder, rp, 'manifest.json'),
        manifest(rp, true),
      );
      final prefs = Preferences(p.join(temp.path, 'settings'))
        ..account = root
        ..world = world
        ..save();
      saveJson(p.join(prefs.home, 'language.json'), {'language': language});
      addTearDown(() => appLanguage = 'zh');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1290, 825);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var launches = 0;
      await tester.pumpWidget(
        BlockDock(dataHome: prefs.home, openGame: () => ++launches == 1),
      );
      for (var i = 0; i < 100 && find.text('Demo').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(appLanguage, language);
      if (language != 'zh') expect(tr('打开游戏'), isNot('打开游戏'));
      Finder button(String label) =>
          find.ancestor(of: find.text(tr(label)), matching: find.byType(Tap));
      final apply = button('应用到世界');
      final open = button('打开游戏');
      for (final width in [1290.0, 960.0]) {
        tester.view.physicalSize = Size(width, 825);
        await tester.pumpAndSettle();
        expect(tester.widget<Tap>(apply).onTap, isNull);
        expect(tester.widget<Tap>(open).onTap, isNotNull);
        final a = tester.getRect(apply);
        final b = tester.getRect(open);
        expect(b.left, greaterThan(a.right));
        expect(b.center.dy, closeTo(a.center.dy, .1));
        expect(b.width, lessThan(a.width));
        expect(b.right, lessThanOrEqualTo(width));
      }
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(launches, 1);
      expect(find.byType(Dialog), findsNothing);
      tester.view.physicalSize = const Size(1290, 825);
      await tester.pump(const Duration(seconds: 4));
      await tester.tap(find.text(tr('启用')));
      await tester.pumpAndSettle();
      expect(find.text(tr('撤销')), findsOneWidget);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(launches, 2);
      expect(
        find.textContaining(tr('无法启动基岩版，请检查 Minecraft 安装和协议关联。')),
        findsOneWidget,
      );
      expect(find.text(tr('撤销')), findsOneWidget);
      expect(World.read(world).config.length, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
