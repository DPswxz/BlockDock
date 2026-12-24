import 'dart:io';
import 'dart:ui' as ui;

import 'package:bedrock_manager/main.dart';
import 'package:bedrock_manager/art.dart';
import 'package:bedrock_manager/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = Directory('artifacts')..createSync(recursive: true);
  final log = File('${dir.path}/preview.log');
  log.writeAsStringSync('渲染开始\n');
  FlutterError.onError = (e) =>
      log.writeAsStringSync('$e\n', mode: FileMode.append);
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  c.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, 256, 256),
      const Radius.circular(50),
    ),
    Paint()..color = const Color(0xff202020),
  );
  c.translate(18, 18);
  const BlockMark().paint(c, const Size.square(220));
  final logo = await recorder.endRecording().toImage(256, 256);
  final data = await logo.toByteData(format: ui.ImageByteFormat.png);
  File('${dir.path}/logo.png').writeAsBytesSync(data!.buffer.asUint8List());
  for (final size in [const Size(1290, 820), const Size(880, 540)]) {
    final key = GlobalKey();
    runApp(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FittedBox(
          child: SizedBox.fromSize(
            size: size,
            child: RepaintBoundary(
              key: key,
              child: MediaQuery(
                data: MediaQueryData(size: size),
                child: const BlockDock(),
              ),
            ),
          ),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 4700));
    final rb = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await rb.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/preview-${size.width.toInt()}.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    {
      // 仅渲染本程序的账户筛选，不调用商店或打开游戏。
      void showLocalInventory(Element e) {
        final widget = e.widget;
        if (widget is Text && widget.data == '账户与商店') {
          e.findAncestorWidgetOfExactType<Tap>()?.onTap?.call();
          return;
        }
        e.visitChildren(showLocalInventory);
      }

      showLocalInventory(key.currentContext! as Element);
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      final account = await rb.toImage();
      final png = await account.toByteData(format: ui.ImageByteFormat.png);
      File('${dir.path}/preview-shop-${size.width.toInt()}.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
      void showCloud(Element e) {
        final widget = e.widget;
        if (widget is Text && widget.data == '库') {
          e.findAncestorWidgetOfExactType<Tap>()?.onTap?.call();
          return;
        }
        e.visitChildren(showCloud);
      }

      showCloud(key.currentContext! as Element);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final cloud = await rb.toImage();
      final bytes = await cloud.toByteData(format: ui.ImageByteFormat.png);
      File('${dir.path}/preview-cloud-${size.width.toInt()}.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    }
  }
  log.writeAsStringSync('渲染完成\n', mode: FileMode.append);
  exit(0);
}
