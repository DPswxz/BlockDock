import 'dart:convert';
import 'dart:io';

import 'package:bedrock_manager/installer.dart';
import 'package:bedrock_manager/replacement_dialog.dart';
import 'package:bedrock_manager/storage.dart';
import 'package:bedrock_manager/widgets.dart' show Tap;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show manifest, rp, zip;

void main() {
  testWidgets('商城名称比本机新，按实际清单对比。相同版本禁用更新，降级与更新均能在最终确认前取消', (tester) async {
    final temp = Directory.systemTemp.createTempSync('bd-confirm-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final store = Directory(p.join(temp.path, 'premium_cache'))..createSync();
    final layout = Layout(
      temp.path,
      p.join(temp.path, 'Shared'),
      '测试',
      store: store.path,
    );
    final prefs = Preferences(p.join(temp.path, 'settings'));
    String pack(String name, String version) {
      final data = manifest(rp, true);
      data['header']['name'] = name;
      data['header']['version'] = version;
      final file = File(p.join(temp.path, '$version.mcpack'));
      file.writeAsBytesSync(
        zip({
          'manifest.json': utf8.encode(jsonEncode(data)),
          'contents.json': [1],
          'signatures.json': [2],
        }),
      );
      return file.path;
    }

    installCatalog(layout, [pack('示例材质 v1.1.1', '1.0.20')], {rp});
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    final context = tester.element(find.byType(Scaffold));
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    for (final (next, label, confirm) in [
      ('1.0.20', '版本相同', '确认覆盖安装'),
      ('1.0.9', '将降级', '确认降级并覆盖'),
      ('1.0.100', '可升级', '确认更新'),
    ]) {
      final batch = prepareInstall(
        layout,
        [pack('示例材质 v2.0', next)],
        expected: {rp},
      );
      try {
        final choice = confirmReplacement(context, batch, product: '示例材质 v2.0');
        await tester.pumpAndSettle();
        expect(find.text('版本对比'), findsOneWidget);
        expect(find.text('当前版本'), findsOneWidget);
        expect(find.text('新版本'), findsOneWidget);
        expect(find.text('v1.0.20'), findsWidgets);
        expect(find.text('v$next'), findsWidgets);
        expect(find.text(label), findsOneWidget);
        final update = tester.widget<Tap>(
          find.ancestor(of: find.text('更新'), matching: find.byType(Tap)),
        );
        expect(update.onTap != null, confirm == '确认更新');
        await tap(confirm == '确认更新' ? '更新' : '覆盖安装');
        expect(find.text(confirm), findsOneWidget);
        expect(find.text('v1.0.20'), findsWidgets);
        expect(find.text('v$next'), findsWidgets);
        if (confirm == '确认降级并覆盖') {
          await tester.tap(find.byTooltip('关闭'));
          await tester.pumpAndSettle();
        } else {
          await tap('取消');
        }
        expect(await choice, isNull);
      } finally {
        batch.dispose();
      }
      expect(layout.scan(null).packs.single.version, '1.0.20');
      expect(TrashItem.list(layout, prefs), isEmpty);
      expect(
        store.listSync().where(
          (e) => p.basename(e.path).startsWith('.blockdock-'),
        ),
        isEmpty,
      );
    }
  });
}
