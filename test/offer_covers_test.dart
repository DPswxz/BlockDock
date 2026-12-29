import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bedrock_manager/delivery.dart';
import 'package:bedrock_manager/market.dart';
import 'package:bedrock_manager/offer_covers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'core_test.dart' show bp, rp, third;

const scope = 'abcdef0123456789';
const host = 'https://content2.prod.catalog.playfab.com';
const url = '$host/cover.png?sig=private';
AccountOffer _item({
  String id = third,
  String? image = url,
  String version = '1.0.3',
}) => AccountOffer.parse({
  'id': id,
  'name': '模拟未下载商品',
  'type': 'addon',
  'packIds': [bp, rp],
  'packIdentity': [
    {'uuid': bp, 'version': version, 'type': 'behaviorpack'},
  ],
  'thumbnail': ?image,
  'files': [
    {'type': 'resourcebinary', 'url': '$host/mod.zip'},
  ],
});

Future<Uint8List> sampleCover() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xfff0a040), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(640, 360);
  picture.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory home;
  setUp(() => home = Directory.systemTemp.createTempSync('bd-cover-'));
  tearDown(() => home.deleteSync(recursive: true));

  test('商城图标不使用商品附件，不接受伪造域名、凭据、压缩包和不安全链接', () {
    for (final address in [
      'http://xforgeassets001.xboxlive.com/unsafe.jpg',
      'https://xforgeassets002.xboxlive.com.evil.test/image.png',
      'https://fake@content2.prod.catalog.playfab.com/x',
      'https://notplayfab.com/x',
      'https://127.0.0.1/cover.png',
      '$host:443/a.zip?sig=123',
      '$host/thumb%2Emcpack',
      '$host/a.MCADDON',
      '$host/b.png#test',
      '$host:444/preview.png',
      '$host/bad%ff',
      '$host/',
    ]) {
      expect(_item(image: address).thumbnail, isNull, reason: address);
    }
    expect(_item(image: null).thumbnail, isNull);
    final item = _item();
    expect(item.thumbnail, Uri.parse(url));
    expect(item.delivery.files.single.path, '/mod.zip');
    final parent = AccountOffer.parse({
      'id': rp,
      'type': 'BundleOffer',
      'name': '礼包',
      'packIds': [bp, rp],
    });
    expect(resolveOffers([parent, item]).single.thumbnail, Uri.parse(url));
  });

  test('生成缩略图，签名变化不重下，重启后离线命中，换版本、图片或目录不会串图', () async {
    final png = await sampleCover();
    var calls = 0;
    Future<FileResponse> fetch(Uri uri) async {
      calls++;
      expect(uri.path, isNot(endsWith('.zip')));
      return (status: 200, length: png.length, bytes: Stream.value(png));
    }

    final a = OfferCovers(home.path, scope, fetch: fetch);
    final first = a.load(_item(), online: true, saved: true)!;
    expect(
      a.load(
        _item(image: '$host/cover.png?sig=new'),
        online: true,
        saved: true,
      ),
      same(first),
    );
    final image = (await first)!;
    final bytes = ByteData.sublistView(image);
    expect((bytes.getUint32(16), bytes.getUint32(20)), (192, 108));
    expect(calls, 1);
    final file = home.listSync(recursive: true).whereType<File>().single;
    expect(
      p.basename(file.path),
      matches(RegExp(r'^[a-f0-9]{64}-[a-f0-9]{64}\.png$')),
    );
    expect(
      utf8.decode(file.readAsBytesSync(), allowMalformed: true),
      isNot(contains('private')),
    );
    a.dispose();
    final b = OfferCovers(home.path, scope, fetch: fetch);
    expect(await b.load(_item(image: null), online: false, saved: true), image);
    expect(
      await b.load(
        _item(image: '$host/cover.png?sig=changed'),
        online: true,
        saved: true,
      ),
      image,
    );
    expect(
      await b.load(
        _item(image: null, version: '1.0.4'),
        online: false,
        saved: true,
      ),
      isNull,
    );
    final c = OfferCovers(home.path, 'aaaaaaaaaaaaaaaa', fetch: fetch);
    expect(
      await c.load(_item(image: null), online: false, saved: true),
      isNull,
    );
    c.dispose();
    expect(calls, 1);
    await b.load(_item(image: '$host/new.png'), online: true, saved: true);
    expect(calls, 2);
    expect(home.listSync(recursive: true).whereType<File>(), hasLength(1));
    b.dispose(clear: true);
    expect(home.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('封面占位、格式及大小限制，失败有冷却，临时登录不写磁盘', () async {
    final png = await sampleCover();
    var now = DateTime.utc(2026);
    var calls = 0;
    final cache = OfferCovers(
      home.path,
      scope,
      clock: () => now,
      fetch: (uri) async {
        calls++;
        final data = uri.path == '/invalid.png' ? Uint8List(128) : png;
        return (
          status: uri.path == '/limit.png' ? 429 : 200,
          length: uri.path == '/large.png' ? 4 * 1024 * 1024 : data.length,
          bytes: Stream.value(data),
        );
      },
    );
    addTearDown(cache.dispose);
    Future<Uint8List?>? load(String path) =>
        cache.load(_item(image: '$host/$path.png'), online: true, saved: false);
    expect(await load('large'), isNull);
    expect(await load('invalid'), isNull);
    expect(await load('invalid'), isNull);
    expect(calls, 2);
    expect(await load('limit'), isNull);
    expect(await load('good'), isNull);
    expect(calls, 3);
    now = now.add(const Duration(minutes: 5));
    expect(await load('good'), isNotNull);
    expect(calls, 4);
    expect(home.listSync(), isEmpty);
  });

  test('快速重排时排队中的同一商品向新行交付图片，只请求一次', () async {
    final png = await sampleCover();
    final gate = Completer<void>();
    var calls = 0;
    final cache = OfferCovers(
      home.path,
      scope,
      fetch: (uri) async {
        calls++;
        await gate.future;
        return (status: 200, length: png.length, bytes: Stream.value(png));
      },
    );
    addTearDown(cache.dispose);
    var firstMounted = true;
    final tasks = List.generate(
      3,
      (i) => cache.load(
        _item(id: 'item-$i'),
        online: true,
        saved: false,
        wanted: () => firstMounted,
      )!,
    );
    firstMounted = false;
    final moved = cache.load(
      _item(id: 'item-2'),
      online: true,
      saved: false,
      wanted: () => true,
    );
    expect(moved, same(tasks.last));
    gate.complete();
    expect((await Future.wait(tasks)).last, isNotNull);
    expect(calls, 3);
  });

  test('并发不超过两个，跳过已滚出视野的等待项，退出后不回写', () async {
    final png = await sampleCover();
    final gate = Completer<void>();
    var calls = 0;
    final cache = OfferCovers(
      home.path,
      scope,
      fetch: (uri) async {
        calls++;
        await gate.future;
        return (status: 200, length: png.length, bytes: Stream.value(png));
      },
    );
    var visible = true;
    final tasks = List.generate(
      8,
      (i) => cache.load(
        _item(id: 'item-$i'),
        online: true,
        saved: true,
        wanted: () => visible,
      )!,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(calls, 2);
    visible = false;
    cache.dispose(clear: true);
    gate.complete();
    expect(await Future.wait(tasks), everyElement(isNull));
    expect(calls, 2);
    expect(home.listSync(recursive: true).whereType<File>(), isEmpty);
  });
}
