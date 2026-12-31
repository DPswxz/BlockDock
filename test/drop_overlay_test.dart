import 'dart:io';

import 'package:bedrock_manager/i18n.dart';
import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets('外部拖入提示覆盖整个窗口，退回、松开和打开对话框时不残留', (tester) async {
    final temp = Directory.systemTemp.createTempSync('blockdock-drop-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = p.join(temp.path, 'com.mojang');
    Directory(p.join(root, 'minecraftWorlds')).createSync(recursive: true);
    final prefs = Preferences(p.join(temp.path, 'settings'))
      ..account = root
      ..save();
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    addTearDown(() => appLanguage = 'zh');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1360, 870);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const channel = MethodChannel('blockdock/windows');
    Future<void> send(String method, [Object? args]) async {
      final reply = await tester.binding.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, args)),
            null,
          );
      channel.codec.decodeEnvelope(reply!);
      await tester.pump();
    }

    await tester.pumpWidget(BlockDock(dataHome: prefs.home));
    final ready = find.text(tr('还没有本地存档'));
    for (var i = 0; i < 100 && ready.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(ready, findsOneWidget);
    await tester.pumpAndSettle();
    final overlay = find.byKey(const ValueKey('file-drop-overlay'));
    final install = find.text(tr('松开即可安装模组'));
    final unsupported = find.text(tr('不支持此文件'));
    final window = tester.getRect(find.byType(Scaffold));
    final original = tester.getRect(ready);
    expect(overlay, findsNothing);
    await send('dragEnter', true);
    expect(tester.getRect(overlay), window);
    expect(tester.getRect(ready), original);
    expect(install, findsOneWidget);
    await send('dragEnter', false);
    expect(tester.getRect(overlay), window);
    expect(unsupported, findsOneWidget);
    expect(install, findsNothing);
    await send('dragLeave');
    expect(overlay, findsNothing);

    await send('dragEnter', true);
    expect(install, findsOneWidget);
    expect(unsupported, findsNothing);
    await send('drop', <String>[]);
    expect(overlay, findsNothing);

    await send('dragEnter', true);
    expect(overlay, findsOneWidget);
    await tester.tap(find.text(tr('新建世界')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(overlay, findsNothing);
    await send('dragLeave');
    await send('dragEnter', true);
    expect(overlay, findsNothing);
    await send('dragLeave');
    await tester.tap(find.text(tr('取消')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(overlay, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
