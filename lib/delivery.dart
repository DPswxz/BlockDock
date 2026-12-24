import 'i18n.dart';

import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart' show InputFileStream, ZipDirectory;
import 'package:crypto/crypto.dart' show sha256;

import 'package:path/path.dart' as p;

import 'model.dart';

part 'download_cache.dart';

// 只使用商城在库中商品的 Contents 中给出的 HTTPS 文件，不拼接下载地址。
// 签名链接仅在本次会话的内存中使用，不传给浏览器、不写入日志。
const _xforgeHosts = {
  'xforgeassets002.xboxlive.com',
  'xforgeassets001.xboxlive.com',
};
bool trustedContent(Uri url) {
  if (url.scheme != 'https' ||
      url.port != 443 ||
      url.userInfo.isNotEmpty ||
      url.hasFragment ||
      url.path.isEmpty ||
      url.path == '/' ||
      url.toString().length > 8192) {
    return false;
  }
  // 仅接受商城实际使用的 XForge 文件主机，不放开整个 xboxlive.com。
  if (_xforgeHosts.contains(url.host)) return true;
  const domains = [
    'playfabusercontent.com',
    'playfabapi.com',
    'playfab.com',
    'minecraft.net',
    'minecraft-services.net',
    'mojang.com',
    'blob.core.windows.net',
    'azureedge.net',
    'azurefd.net',
  ];
  return domains.any((host) => url.host == host || url.host.endsWith('.$host'));
}

int? _version(String value) {
  final parts = value.split('.');
  if (parts.length > 4) return null;
  var n = 0;
  for (var i = 0; i < 3; i++) {
    final x = i < parts.length ? int.tryParse(parts[i]) : 0;
    if (x == null || x < 0 || x > 65535) return null;
    n = n * 65536 + x;
  }
  return n;
}

enum DeliveryIssue {
  available('可直装'),
  missing('目录未同步'),
  noContent('商城未提供直装文件'),
  noLink('缺少下载链接'),
  untrusted('文件来源未确认'),
  unsupported('附件格式不支持'),
  incompatible('游戏版本不匹配'),
  tooMany('附件过多');

  const DeliveryIssue(this._label);
  String get label => tr(_label);
  final String _label;
}

class CatalogDelivery {
  final List<Uri> files;
  final Map<Uri, String> attachmentIds;
  final String reason;
  final DeliveryIssue issue;
  const CatalogDelivery._(
    this.files,
    this.reason,
    this.issue, [
    this.attachmentIds = const {},
  ]);
  CatalogDelivery subset(Iterable<Uri> requested) => CatalogDelivery._(
    List.unmodifiable(requested),
    reason,
    issue,
    attachmentIds,
  );
  bool get available => files.isNotEmpty;
  factory CatalogDelivery.read(Json item, String version) {
    CatalogDelivery unavailable(DeliveryIssue issue, String why) =>
        CatalogDelivery._(const [], why, issue);
    if (item['listed'] == false) {
      return unavailable(DeliveryIssue.missing, tr('未读取到该商品的目录详情。请先重新同步库。'));
    }
    final raw = item['files'];
    final count = item['contentCount'];
    if (count is int && count > 100) {
      return unavailable(DeliveryIssue.tooMany, tr('商城附件超过 100 个，无法安全确认安装范围。'));
    }
    if (raw is! List || raw.isEmpty) {
      if (count is int && count > 0) {
        return unavailable(
          DeliveryIssue.noLink,
          tr('商城列出了附件，但未提供可用的 HTTPS 文件链接。'),
        );
      }
      return unavailable(
        DeliveryIssue.noContent,
        tr('商城只返回了商品信息，没有提供可直接下载的模组文件。'),
      );
    }
    final game = _version(version);
    final urls = <Uri>{};
    final attachmentIds = <Uri, String>{};
    // 同一商品可同时列出通用包和按客户端版本优化的 resourcebinary。
    // 仅对有明确优化标记的同类附件择一，独立分发的行为包和资源包仍同时取回。
    final variants = <int, Set<Uri>>{};
    final standard = <Uri>{};
    final ranges = <String>{};
    var trusted = false, hasUrl = false;
    for (final f in raw.whereType<Json>()) {
      final url = f['url'];
      if (url is! String ||
          url.length > 8192 ||
          url.contains(RegExp(r'[\s\\]'))) {
        continue;
      }
      hasUrl = true;
      final uri = Uri.tryParse(url);
      if (uri == null || !trustedContent(uri)) continue;
      trusted = true;
      final type = f['type'].toString().toLowerCase().replaceAll(
        RegExp('[^a-z]'),
        '',
      );
      // 商城的皮肤、世界和预览也可能装在 ZIP 中，明确的附件类型优先于扩展名。
      final world = {
        'worldtemplate',
        'world',
      }.contains(item['type'].toString().toLowerCase());
      final worldFile =
          world &&
          {
            'worldbinary',
            'worldtemplate',
            'worldtemplatebinary',
          }.contains(type);
      if (world && !worldFile && type != 'resourcebinary') continue;
      if (!worldFile &&
          const {
            'skinbinary',
            'skinpack',
            'skinpackbinary',
            'worldbinary',
            'worldtemplate',
            'worldtemplatebinary',
            'previewvideo',
            'previewimage',
            'thumbnail',
            'personabinary',
          }.contains(type)) {
        continue;
      }
      final ext = p.posix.extension(uri.path.toLowerCase());
      const packages = {
        'mcaddon',
        'mcpack',
        'addon',
        'resourcepack',
        'behaviorpack',
        'texturepack',
        'pack',
        'zip',
      };
      if (!worldFile &&
          !const {'.mcaddon', '.mcpack', '.zip'}.contains(ext) &&
          !packages.contains(type)) {
        continue;
      }
      final minText = (f['min'] ?? '').toString();
      final maxText = (f['max'] ?? '').toString();
      final low = minText.isEmpty ? 0 : _version(minText);
      final high = maxText.isEmpty ? 0xffffffffffff : _version(maxText);
      if (game == null ||
          low == null ||
          high == null ||
          game < low ||
          game > high) {
        if (low != null && high != null) {
          ranges.add(
            tr("{0} 至 {1}", [
              minText.isEmpty ? tr(tr("不限")) : minText,
              maxText.isEmpty ? "不限" : maxText,
            ]),
          );
        } else {
          ranges.add(tr('未能解析兼容范围'));
        }
        continue;
      }
      final id = f['contentId'];
      if (id is String && id.isNotEmpty && id.length <= 256) {
        attachmentIds[uri] = jsonEncode([id, type, f['optimizedFor']]);
      }
      if (worldFile || type == 'resourcebinary') {
        final tag = (f['optimizedFor'] ?? '').toString();
        if (tag.isEmpty) {
          standard.add(uri);
        } else {
          final threshold = _version(tag);
          if (threshold == null || game < threshold) {
            ranges.add(tr("优化版要求 {0} 或更高", [tag]));
            continue;
          }
          (variants[threshold] ??= <Uri>{}).add(uri);
        }
      } else {
        urls.add(uri);
      }
    }
    if (variants.isNotEmpty && standard.length <= 1) {
      final best = variants.keys.reduce((a, b) => a > b ? a : b);
      urls.addAll(variants[best]!);
    } else {
      urls.addAll(standard);
    }
    if (urls.isEmpty) {
      if (ranges.isNotEmpty) {
        return unavailable(
          DeliveryIssue.incompatible,
          tr("当前配置为基岩版 {0}，未找到兼容附件。商城标注的范围为 {1}。", [
            version,
            ranges.take(3).join("、"),
          ]),
        );
      }
      if (trusted) {
        return unavailable(
          DeliveryIssue.unsupported,
          tr('附件类型或扩展名无法识别为可安装的模组包。'),
        );
      }
      if (hasUrl) {
        return unavailable(
          DeliveryIssue.untrusted,
          tr('商城返回的链接不符合 HTTPS 文件来源检查，已停止直装。'),
        );
      }
      return unavailable(DeliveryIssue.noLink, tr('商城没有提供可用的下载链接。'));
    }
    if (urls.length > 16) {
      return unavailable(DeliveryIssue.tooMany, tr('这个商品的附件过多，请通过游戏安装。'));
    }
    return CatalogDelivery._(
      List.unmodifiable(urls),
      '',
      DeliveryIssue.available,
      Map.unmodifiable(attachmentIds),
    );
  }
}

typedef FileResponse = ({int status, int length, Stream<List<int>> bytes});
typedef FetchContent = Future<FileResponse> Function(Uri url);

class DownloadCancelled implements Exception {}

class MissingAttachment extends Problem {
  final int status;
  MissingAttachment(this.status)
    : super(
        tr("方块仓访问当前直装链接时收到 HTTP {0}。游戏内可能仍可下载。若已在游戏中安装，请检查本机文件。", [status]),
      );
}

bool isLegacyAttachment(Uri uri) =>
    _xforgeHosts.contains(uri.host) && trustedContent(uri);

// 旧 XForge 文件节点会对默认 Dart 请求返回 404。三个阶段使用相同的
// 兼容标识并明确标出方块仓。仅对商城返回的两个 XForge HTTPS 主机生效。
Future<HttpClientRequest> _openAttachmentRequest(
  HttpClient client,
  Uri uri, {
  required bool head,
}) async {
  if (!trustedContent(uri)) throw Problem(tr('商城文件地址未通过检查。'));
  final request = head ? await client.headUrl(uri) : await client.getUrl(uri);
  request.followRedirects = false;
  request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
  if (isLegacyAttachment(uri)) {
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'BlockDock (compatible; libhttpclient/1.0.0.0)',
    );
  }
  return request;
}

/// 仅核对旧 XForge 链接是否明确返回 404/410；不请求文件体，不跟随重定向。
/// 超时、服务器不支持 HEAD 等均不能据此判定文件已移除。
Future<int?> checkAttachment(
  CatalogDelivery delivery, {
  Future<int> Function(Uri uri)? head,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  Future<int> status(Uri uri) async {
    final request = await _openAttachmentRequest(client, uri, head: true);
    final response = await request.close().timeout(const Duration(seconds: 6));
    return response.statusCode;
  }

  try {
    for (final uri in delivery.files.where(isLegacyAttachment)) {
      final code = await (head ?? status)(uri);
      if (code == 404 || code == 410) return code;
    }
  } catch (_) {
    // 不把含临时链接的网络异常传给 UI。
  } finally {
    client.close(force: true);
  }
  return null;
}

// 只读取准备安装的附件的响应头，不读取文件内容、不跟随跳转。
// 部分商城节点不提供长度，不能把未知长度误算成 0 或只展示合计的一部分。
Future<int?> estimateDownload(
  CatalogDelivery delivery, {
  Future<int?> Function(Uri)? head,
}) async {
  if (!delivery.available || !delivery.files.every(trustedContent)) return null;
  final client = HttpClient()
    ..autoUncompress = false
    ..connectionTimeout = const Duration(seconds: 3)
    ..maxConnectionsPerHost = 4;
  Future<int?> length(Uri uri) async {
    final request = await _openAttachmentRequest(client, uri, head: true);
    final response = await request.close();
    return response.statusCode == 200 ? response.contentLength : null;
  }

  try {
    final sizes = await Future.wait(delivery.files.map(head ?? length))
        .timeout(const Duration(seconds: 4));
    var total = 0;
    for (final size in sizes) {
      if (size == null || size <= 0) return null;
      total += size;
    }
    return total;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

class CatalogTransfer {
  final HttpClient _client = HttpClient()
    ..autoUncompress = false
    ..connectionTimeout = const Duration(seconds: 15);
  static const limit = 1024 * 1024 * 1024;
  bool _cancelled = false;
  void cancel() {
    _cancelled = true;
    _client.close(force: true);
  }

  Future<FileResponse> _request(Uri url) async {
    final request = await _openAttachmentRequest(_client, url, head: false);
    final response = await request.close().timeout(const Duration(seconds: 30));
    return (
      status: response.statusCode,
      length: response.contentLength,
      bytes: response,
    );
  }

  // 临时文件仅在回调期间可用。即使取消、下载不完整或校验失败也清理。
  Future<T> run<T>(
    CatalogDelivery delivery, {
    required Future<T> Function(List<String>) install,
    required void Function(int index, int count, int bytes, int length)
    progress,
    FetchContent? fetch,
    DownloadSelection? cache,
  }) async {
    if (!delivery.available) throw Problem(delivery.reason);
    if (cache != null && !identical(cache.request.delivery, delivery)) {
      throw Problem(tr('下载项目已变化，请重新确认。'));
    }
    final temp = await Directory.systemTemp.createTemp('BlockDock-download-');
    try {
      var total = cache?.cachedBytes ?? 0;
      if (total > limit) throw Problem(tr('本次安装文件总大小超过 1 GB。'));
      final paths = <String>[];
      final remaining = cache?.remaining.files.length ?? delivery.files.length;
      var next = 0;
      for (final uri in delivery.files) {
        if (!trustedContent(uri)) throw Problem(tr('商城文件地址未通过检查。'));
        final file = File(p.join(temp.path, 'pack-${paths.length}.zip'));
        paths.add(file.path);
        if (cache != null && cache._hits.containsKey(uri)) {
          if (_cancelled) throw DownloadCancelled();
          await cache._restore(uri, file);
        }
      }
      for (var i = 0; i < delivery.files.length; i++) {
        final uri = delivery.files[i];
        if (cache?._hits.containsKey(uri) == true) continue;
        next++;
        if (_cancelled) throw DownloadCancelled();
        if (!trustedContent(uri)) throw Problem(tr('商城文件地址未通过检查。'));
        final response = await (fetch ?? _request)(uri);
        if (_cancelled) throw DownloadCancelled();
        if (response.status == 404 || response.status == 410) {
          throw MissingAttachment(response.status);
        }
        if (response.status != 200) {
          throw Problem(
            tr("文件服务返回 HTTP {0}。请重新同步库，或通过游戏安装。", [response.status]),
          );
        }
        if (response.length > limit - total) {
          throw Problem(tr('本次下载总大小超过 1 GB。'));
        }
        final file = File(paths[i]);
        final out = await file.open(mode: FileMode.write);
        var received = 0;
        final header = <int>[];
        try {
          await for (final data in response.bytes.timeout(
            const Duration(seconds: 30),
          )) {
            if (_cancelled) throw DownloadCancelled();
            received += data.length;
            total += data.length;
            if (total > limit) throw Problem(tr('本次下载总大小超过 1 GB。'));
            if (header.length < 4) {
              header.addAll(data.take(4 - header.length));
              if (header.length == 4 &&
                  (header[0] != 80 ||
                      header[1] != 75 ||
                      header[2] != 3 ||
                      header[3] != 4)) {
                throw Problem(tr('文件不是可安装的模组压缩包，请通过基岩版下载。'));
              }
            }
            await out.writeFrom(data);
            progress(next, remaining, received, response.length);
          }
        } finally {
          await out.close();
        }
        if (received < 4 ||
            (response.length >= 0 && received != response.length)) {
          throw Problem(tr('下载不完整，请稍后重试。'));
        }
        if (cache != null) await cache._save(uri, file);
      }
      if (_cancelled) throw DownloadCancelled();
      return await install(paths);
    } on Problem {
      rethrow;
    } on FileSystemException {
      throw Problem(tr('写入失败，请检查磁盘空间与目录权限。'));
    } catch (_) {
      if (_cancelled) throw DownloadCancelled();
      throw Problem(tr('下载中断或模组包无法读取。请重新同步后再试。'));
    } finally {
      _client.close(force: true);
      if (await temp.exists()) await temp.delete(recursive: true);
    }
  }
}
