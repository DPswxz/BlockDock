import 'dart:io';

import 'package:bedrock_manager/delivery.dart';
import 'package:bedrock_manager/offer_covers.dart';
import 'package:bedrock_manager/market.dart';
import 'package:flutter_test/flutter_test.dart';

import 'core_test.dart' show zip;
import 'offer_covers_test.dart' show sampleCover;

// 请求仍在真实下载代码中生成。仅将网络连接指向本机临时 HTTP 服务。
class _LocalTransport extends HttpOverrides {
  _LocalTransport(this.port);
  final int port;
  final requests = <(Uri, HttpClientRequest)>[];

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _LocalClient(super.createHttpClient(context), this);
}

class _LocalClient extends Fake implements HttpClient {
  _LocalClient(this.inner, this.transport);
  final HttpClient inner;
  final _LocalTransport transport;

  Future<HttpClientRequest> _open(String method, Uri url) async {
    final request = await inner.openUrl(
      method,
      Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: transport.port,
        path: '/fixture.zip',
      ),
    );
    transport.requests.add((url, request));
    return request;
  }

  @override
  Future<HttpClientRequest> headUrl(Uri url) => _open('HEAD', url);
  @override
  Future<HttpClientRequest> getUrl(Uri url) => _open('GET', url);
  @override
  set connectionTimeout(Duration? value) => inner.connectionTimeout = value;
  @override
  set maxConnectionsPerHost(int? value) => inner.maxConnectionsPerHost = value;
  @override
  set autoUncompress(bool value) => inner.autoUncompress = value;
  @override
  void close({bool force = false}) => inner.close(force: force);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('封面请求只读取商城图片，不跟随重定向，不带账号信息，不请求模组', () async {
    final png = await sampleCover();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final transport = _LocalTransport(server.port);
    var count = 0;
    server.listen((request) async {
      final res = request.response;
      if (++count == 1) {
        res.statusCode = 302;
        res.headers.set(
          HttpHeaders.locationHeader,
          'https://example.invalid/other.jpg',
        );
      } else {
        res.headers.contentType = ContentType('image', 'png');
        res.contentLength = png.length;
        res.add(png);
      }
      await res.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      final cache = OfferCovers('unused', 'aaaaaaaaaaaaaaaa');
      try {
        for (final path in ['one', 'two']) {
          final item = AccountOffer.parse({
            'id': path,
            'packIds': ['pack'],
            'type': 'addon',
            'thumbnail': 'https://xforgeassets002.xboxlive.com/$path.png',
            'files': [
              {
                'url': 'https://xforgeassets002.xboxlive.com/mod.zip',
                'type': 'resourcebinary',
              },
            ],
          });
          final result = await cache.load(item, online: true, saved: false);
          expect(result, path == 'one' ? isNull : isNotNull);
        }
      } finally {
        cache.dispose();
      }
    }, transport);
    expect(count, 2);
    for (final (url, request) in transport.requests) {
      expect(url.path, endsWith('.png'));
      expect(request.method, 'GET');
      expect(request.followRedirects, isFalse);
      expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
      expect(request.headers.value(HttpHeaders.cookieHeader), isNull);
    }
  });

  for (final host in [
    'xforgeassets001.xboxlive.com',
    'xforgeassets002.xboxlive.com',
    'content2.prod.catalog.playfab.com',
  ]) {
    test('$host 检查、预估和下载遵守同一请求规则，预检仅读响应头', () async {
      final legacy = host.startsWith('xforge');
      final content = zip({
        'test.txt': [1, 2, 3],
      });
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final transport = _LocalTransport(server.port);
      final methods = <String>[];
      server.listen((request) async {
        methods.add(request.method);
        final userAgent =
            request.headers.value(HttpHeaders.userAgentHeader) ?? '';
        final compatible =
            userAgent.contains('BlockDock') &&
            userAgent.contains('libhttpclient/1.0.0.0');
        final res = request.response;
        if (compatible != legacy) {
          res.statusCode = 404;
        } else {
          res.contentLength = content.length;
          if (request.method == 'GET') res.add(content);
        }
        await res.close();
      });
      final url = Uri.parse('https://$host/example/primary.zip?test=fixture');
      final delivery = CatalogDelivery.read({
        'files': [
          {'url': url.toString(), 'type': 'resourcebinary'},
        ],
      }, '1.26.71');
      await HttpOverrides.runWithHttpOverrides(() async {
        final headers = await attachmentHeads([url, url]);
        expect(missingAttachment([url], headers), isNull);
        expect(attachmentTotal([url], headers), content.length);
        expect(await estimateDownload(delivery), content.length);
        expect(methods, ['HEAD', 'HEAD']);
        final received = await CatalogTransfer().run(
          delivery,
          progress: (_, _, _, _) {},
          install: (paths) => File(paths.single).readAsBytes(),
        );
        expect(received, content);
      }, transport);
      expect(methods, ['HEAD', 'HEAD', 'GET']);
      for (final (uri, req) in transport.requests) {
        expect(uri, url);
        expect(req.followRedirects, isFalse);
        expect(req.headers.value(HttpHeaders.acceptEncodingHeader), 'identity');
        expect(req.headers.value(HttpHeaders.authorizationHeader), isNull);
        expect(req.headers.value(HttpHeaders.cookieHeader), isNull);
        expect(req.headers.value(HttpHeaders.rangeHeader), isNull);
      }
    });
  }
}
