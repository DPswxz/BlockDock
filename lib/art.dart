import 'dart:math';

import 'package:material_ui/material_ui.dart';

// 原创熔炉图标。图案按格绘制，窗口和程序图标共用。
class BlockMark extends CustomPainter {
  const BlockMark();
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 18, size.height / 18);
    const rows = [
      '111111111111111111',
      '144444443444444431',
      '133332333331333321',
      '132222222222222221',
      '132100000000001221',
      '132100000000001321',
      '132111111111111321',
      '134444444444444321',
      '123333323333333221',
      '132111111111111321',
      '131000050000000121',
      '131000065000500121',
      '131005067506600121',
      '131056677667650121',
      '131566788877665121',
      '135566666666665321',
      '122223333333222221',
      '111111111111111111',
    ];
    const colors = [
      0xff191818,
      0xff363638,
      0xff555559,
      0xff87878a,
      0xffbdbdbe,
      0xffc44b13,
      0xffff8419,
      0xffffc034,
      0xfffff4ad,
    ];
    final paint = Paint()..isAntiAlias = false;
    for (int y = 0; y < rows.length; y++) {
      for (int x = 0; x < rows[y].length; x++) {
        c.drawRect(
          Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
          paint..color = Color(colors[rows[y].codeUnitAt(x) - 48]),
        );
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// 手绘像素矿道。横幅缩放时保留右侧木梁、矿石和熔岩瀑布。
class Mineshaft extends CustomPainter {
  const Mineshaft();
  @override
  void paint(Canvas c, Size size) {
    c.save();
    final scale = size.height / 72;
    c.scale(scale, scale);
    final w = (size.width / scale).ceil();
    final paint = Paint()..isAntiAlias = false;
    final rand = Random(391);
    void rect(int x, int y, int width, int height, int color) {
      c.drawRect(
        Rect.fromLTWH(
          x.toDouble(),
          y.toDouble(),
          width.toDouble(),
          height.toDouble(),
        ),
        paint..color = Color(color),
      );
    }

    void glow(int x, int y, int radius, int color) {
      final center = Offset(x.toDouble(), y.toDouble());
      final r = Rect.fromCircle(center: center, radius: radius.toDouble());
      c.drawRect(
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [Color(color), Color(color & 0xffffff)],
          ).createShader(r),
      );
    }

    final sky = Rect.fromLTWH(0, 0, w.toDouble(), 72);
    c.drawRect(
      sky,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xff17191b),
            Color(0xff493128),
            Color(0xffa44619),
            Color(0xffff8923),
          ],
          stops: [0, .50, .82, 1],
        ).createShader(sky),
    );
    final lava = w - 187;
    void stone(
      int x,
      int y,
      int n, {
      int base = 0xff333335,
      int high = 0xff47484a,
      int low = 0xff27282a,
    }) {
      rect(x, y, n, n, base);
      rect(x, y, n, 1, high);
      rect(x, y + n - 1, n, 1, low);
      for (int i = 0; i < n; i++) {
        final dx = rand.nextInt(n - 3), dy = rand.nextInt(n - 2) + 1;
        rect(
          x + dx,
          y + dy,
          1 + rand.nextInt(3),
          1 + rand.nextInt(2),
          rand.nextBool() ? high : low,
        );
      }
    }

    void ore(int x, int y, int n, bool diamond) {
      stone(x, y, n, base: 0xff393a3c, high: 0xff515154, low: 0xff272729);
      final points = [(2, 4), (5, 2), (10, 6), (3, 10), (7, 8), (10, 12)];
      for (final point in points) {
        final a = x + point.$1, b = y + point.$2;
        rect(a, b, 3, 3, diamond ? 0xff27608a : 0xff9b351d);
        rect(a, b, 2, 2, diamond ? 0xff50c6ed : 0xffed5829);
        rect(a, b, 2, 1, diamond ? 0xffbbf5ff : 0xffffb637);
      }
    }

    void wood(int x, int y, int width, int height, {bool vertical = true}) {
      rect(x, y, width, height, 0xff41261c);
      rect(x + 1, y + 1, width - 2, height - 2, 0xff85502b);
      rect(x, y, 1, height, 0xffd38341);
      rect(x, y, width, 1, 0xffb26c36);
      for (int i = 0; i < (height + width) ~/ 2; i++) {
        final a = rand.nextInt(width - 2), b = rand.nextInt(height - 2);
        rect(
          x + 1 + a,
          y + 1 + b,
          vertical ? 1 : min(5, width - a - 2),
          vertical ? min(5, height - b - 2) : 1,
          rand.nextBool() ? 0xff673b22 : 0xffac6632,
        );
      }
      for (int i = 0; i < (vertical ? height : width); i += 9) {
        rect(
          x + (vertical ? 0 : i),
          y + (vertical ? i : 0),
          vertical ? width : 1,
          vertical ? 1 : height,
          0xff563120,
        );
      }
    }

    void stream(int x, int y, int width, int floor) {
      glow(x + width ~/ 2, y + 8, 31, 0xaaaa3d00);
      rect(x, y, width, floor - y, 0xffbc3e0e);
      for (int xx = 0; xx < width; xx++) {
        rect(
          x + xx,
          y,
          1,
          floor - y,
          [0xffef5b0b, 0xffff7813, 0xffff991d][rand.nextInt(3)],
        );
        for (int i = 0; i < 7; i++) {
          final top = y + rand.nextInt(floor - y);
          rect(
            x + xx,
            top,
            1,
            min(floor - top, rand.nextInt(9) + 1),
            rand.nextBool() ? 0xffffb32c : 0xffde4907,
          );
        }
      }
      glow(x, floor, 30, 0x99ff7300);
    }

    for (var x = w - 360; x < w; x += 6) {
      final roof = rand.nextInt(5) * 4 + 4;
      rect(x, 0, 6, roof, 0xff252121);
      rect(x, roof, 6, 2, 0xff603823);
      final a = rand.nextInt(4) * 5;
      rect(x, 53 - a, 6, a + 13, 0xff482b20);
      rect(x, 52 - a, 6, 1, 0xff985025);
    }
    for (final x in [w - 234, w - 162, w - 126, w - 106, w - 35]) {
      rect(x, 0, 12, 62, 0xff302221);
      rect(x, 9, 3, 51, 0xff4e2c1d);
      rect(x - 6, 43, 22, 18, 0xff322323);
    }
    stream(lava + 45, 27, 4, 59);
    rect(lava - 37, 37, 148, 3, 0xff2b211d);
    for (var i = 0; i < 8; i++) {
      rect(lava - 32 + i * 19, 38, 3, 14, 0xff2b211d);
      rect(lava - 34 + i * 19, 35, 3, 2, 0xff44241c);
    }
    for (var y = 57; y < 72; y++) {
      rect(w - 340, y, 340, 1, y.isEven ? 0xfff4690f : 0xfff99012);
      for (var i = 0; i < 38; i++) {
        rect(
          w - 340 + rand.nextInt(340),
          y,
          rand.nextInt(9) + 1,
          1,
          [0xffffbc27, 0xffdb440b, 0xffffd852, 0xffec520d][i % 4],
        );
      }
    }
    stream(lava, 6, 11, 61);
    stream(lava - 6, 13, 4, 57);
    for (int i = 0; i < 39; i++) {
      final x = w - 385 + i * 10;
      final n = rand.nextInt(3);
      for (int j = 0; j <= n; j++) {
        stone(
          x,
          j * 10 - 7,
          10,
          base: 0xff2b292a,
          low: 0xff201e1f,
          high: 0xff393536,
        );
      }
      rect(x, n * 10 + 3, 10, 1, 0xff764528);
    }
    for (int i = 0; i < 13; i++) {
      final x = lava - 146 + i * 10;
      final start = 14 + i * 3 + rand.nextInt(3) * 5;
      for (int y = start; y < 72; y += 10) {
        stone(x, y, 10);
      }
    }
    for (int i = 0; i < 15; i++) {
      final x = w - 150 + i * 10;
      final y = i < 5 ? 65 - 5 * i : 27 + rand.nextInt(4) * 5;
      for (int j = y; j < 72; j += 10) {
        stone(x, j, 10, base: 0xff292527, low: 0xff1e1d1e, high: 0xff46332a);
      }
    }
    // 暗处的远景支架与近处的矿道轨枕。
    for (final x in [w - 102, w - 63]) {
      wood(x, 18, 5, 36);
      wood(x - 3, 16, 13, 5, vertical: false);
    }
    for (int i = 0; i < 3; i++) {
      wood(w - 126, 46 + i * 4, 122, 5, vertical: false);
    }
    for (var i = 0; i < 19; i++) {
      rect(w - 124 + i * 7, 43, 3, 4, 0xff563224);
      rect(w - 124 + i * 7, 43, 3, 1, 0xffad7642);
    }
    rect(w - 126, 44, 126, 1, 0xffe7a769);
    rect(w - 126, 46, 126, 1, 0xff827068);
    for (final x in [w - 116, w - 35]) {
      wood(x, 11, 8, 35);
      wood(x - 2, 56, 10, 21);
      for (final d in [15, 40, 57]) {
        rect(x - 1, d, 10, 3, 0xff382c28);
        rect(x, d, 8, 1, 0xffa48c72);
      }
    }
    wood(w - 122, 7, 98, 8, vertical: false);
    for (int k = 0; k < 5; k++) {
      rect(w - 108 + k * 2, 22 - k * 2, 4, 4, 0xff86512c);
      rect(w - 39 - k * 2, 22 - k * 2, 4, 4, 0xff714126);
    }
    // 铁链灯笼与箱子。
    final light = w - 86;
    for (int i = 0; i < 4; i++) {
      rect(light - 1, 15 + 2 * i, 3, 2, 0xff25211f);
      rect(light, 15 + 2 * i, 1, 1, 0xff987b56);
    }
    glow(light, 27, 32, 0xc8ff7100);
    glow(light, 27, 17, 0xbbffab28);
    rect(light - 4, 23, 9, 10, 0xff472922);
    rect(light - 3, 22, 7, 2, 0xff6a402a);
    rect(light - 3, 24, 7, 7, 0xffffa51b);
    rect(light - 2, 25, 5, 5, 0xffffec73);
    rect(light - 1, 26, 3, 3, 0xfffff9cd);
    rect(light - 4, 31, 9, 1, 0xffc76a1c);
    final chest = w - 72;
    rect(chest, 29, 21, 15, 0xff301b15);
    rect(chest + 1, 30, 19, 4, 0xffd1832c);
    rect(chest + 1, 30, 19, 1, 0xffffcb59);
    rect(chest + 1, 35, 19, 8, 0xffb96823);
    rect(chest + 2, 35, 16, 7, 0xffdf8d2d);
    rect(chest + 9, 33, 3, 5, 0xff644539);
    rect(chest + 9, 33, 2, 4, 0xffefdaaf);
    for (int i = 0; i < 6; i++) {
      for (int j = 0; j < 2; j++) {
        stone(w - 96 + 16 * i, 56 + 16 * j, 16);
      }
    }
    ore(w - 80, 56, 16, true);
    ore(w - 64, 56, 16, true);
    ore(w - 113, 56, 16, false);
    for (var i = 0; i < 4; i++) {
      stone(w - 23, 16 * i + 4, 16);
      stone(w - 7, 16 * i + 4, 16);
    }
    ore(w - 23, 36, 16, true);
    for (int i = 0; i < 98; i++) {
      final x = lava + rand.nextInt(133) - 59, y = rand.nextInt(48) + 23;
      if (rand.nextBool()) rect(x, y, 1, 1, 0xfffea441);
      if (i % 5 == 0) glow(x, y, 3, 0xafff6900);
    }
    c.drawRect(
      sky,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xff202021),
            Color(0xff222223),
            Color(0xde211f1e),
            Color(0x06241b18),
          ],
          stops: [0, .19, .36, .565],
        ).createShader(sky),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
