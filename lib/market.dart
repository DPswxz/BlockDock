import 'i18n.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'delivery.dart';
import 'model.dart';
import 'mods.dart';
import 'trash.dart';
import 'storage.dart' show WorldTemplate;

final _guid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
bool validApplication(String value) =>
    _guid.hasMatch(value.toLowerCase()) &&
    value != '00000000-0000-0000-0000-000000000000';

typedef CatalogPack = ({String version, Kind? kind});

// 混合商品只剔除商城明确标注为皮肤的 ID。缺失或冲突的标识不能猜测或丢弃。
Set<String> _skinIds(Json item, Set<String> owned) {
  final identities = item['packIdentity'];
  if (identities is! List || identities.length > 256) return const {};
  final skins = <String>{}, others = <String>{};
  var hasMod = false;
  for (final row in identities.whereType<Json>()) {
    final id = row['uuid'].toString().trim().toLowerCase();
    if (!validApplication(id) || !owned.contains(id)) continue;
    final type = row['type'].toString().toLowerCase();
    if (type == 'skinpack' || type == 'skin_pack') {
      skins.add(id);
    } else {
      others.add(id);
      if (const {
        'resourcepack',
        'behaviorpack',
        'texturepack',
      }.contains(type)) {
        hasMod = true;
      }
    }
  }
  return hasMod ? skins.difference(others) : const {};
}

// 商品展示名和客户端兼容范围都不能说明包版本。仅采用匹配库中 UUID 的版本记录。
Map<String, CatalogPack> _catalogVersions(Json item, Set<String> owned) {
  final result = <String, CatalogPack>{};
  final conflicts = <String>{};
  final rows = item['packIdentity'];
  if (rows is! List || rows.length > 256) return const {};
  for (final row in rows.whereType<Json>()) {
    final id = (row['uuid'] ?? '').toString().trim().toLowerCase();
    if (!validApplication(id) ||
        !owned.contains(id) ||
        conflicts.contains(id)) {
      continue;
    }
    final raw = (row['version'] ?? '').toString();
    if (!RegExp(r'^\d{1,9}\.\d{1,9}\.\d{1,9}$').hasMatch(raw)) continue;
    final kind = switch ((row['type'] ?? '').toString().toLowerCase()) {
      'resourcepack' || 'texturepack' => Kind.resource,
      'behaviorpack' => Kind.behavior,
      _ => null,
    };
    final entry = (version: versionParts(raw).join('.'), kind: kind);
    if (result.containsKey(id) && result[id] != entry) {
      conflicts.add(id);
      result.remove(id);
    } else {
      result[id] = entry;
    }
  }
  return Map.unmodifiable(result);
}

class AccountOffer {
  final String id, title, type, creator;
  final Set<String> packIds, skinIds;
  final Map<String, CatalogPack> versions;
  final bool incomplete;
  final CatalogDelivery delivery;
  final Set<String> bundleNames;
  bool get bundle => type.toLowerCase().contains('bundle');
  bool get completeIds =>
      !incomplete && packIds.isNotEmpty && packIds.every(validApplication);
  String get productId => validApplication(id) ? id : '';
  bool get template => _label == '世界模板';
  bool get direct =>
      (mod ||
          template &&
              packIds.length == 1 &&
              versions.length == 1 &&
              delivery.files.length == 1) &&
      completeIds &&
      delivery.available;
  AccountOffer._(
    this.id,
    this.title,
    this.type,
    this.creator,
    this.packIds,
    this.skinIds,
    this.versions,
    this.incomplete,
    this.delivery, [
    this.bundleNames = const {},
  ]);
  AccountOffer _withBundles(Set<String> names, {Set<String>? remaining}) =>
      AccountOffer._(
        id,
        title,
        type,
        creator,
        remaining == null ? packIds : Set.unmodifiable(remaining),
        skinIds,
        versions,
        incomplete,
        delivery,
        Set.unmodifiable(names),
      );
  factory AccountOffer.parse(Json item, {String version = '1.26.71'}) {
    String read(String key) => plain((item[key] as String?) ?? '');
    final raw = (item['packIds'] as List).cast<String>();
    final ids = raw
        .map((v) => v.trim().toLowerCase())
        .where((v) => v.isNotEmpty)
        .toSet();
    final skins = _skinIds(item, ids);
    ids.removeAll(skins);
    return AccountOffer._(
      read('id'),
      read('name'),
      read('type'),
      read('creator'),
      Set.unmodifiable(ids),
      Set.unmodifiable(skins),
      read('type').toLowerCase().contains('bundle')
          ? const {}
          : _catalogVersions(item, ids),
      raw.isEmpty || raw.any((v) => v.trim().isEmpty),
      CatalogDelivery.read(item, version),
    );
  }
  // 同一商品有社区译名和商城译名。别名只参与展示与搜索，不影响包匹配或版本判断。
  static const _aliases = {
    '5f790e2c-51d8-4765-bfd0-ca52c1e0f05f': (
      title: '更多生物群系 · Biomes O’ Plenty',
      keywords: "更多生物群系 更多生物群落 丰盛的生物群落 biomes o' plenty biomes o’ plenty biomes o plenty biomes o'plenty",
    ),
  };
  String? get alias => _aliases[id.toLowerCase()]?.title;
  String get displayName {
    final preferred = alias;
    if (preferred != null) return tr(preferred);
    if (title.isNotEmpty) return title;
    return id.isEmpty ? tr('未命名商品') : tr("商品 {0}", [id]);
  }

  String get label => tr(_label);
  String get _label => switch (type.toLowerCase()) {
    'addon' || 'behaviorpack' || 'add-on' => '附加包',
    'resourcepack' || 'texturepack' => '资源包',
    'mashup' => '混搭包',
    'worldtemplate' || 'world' => '世界模板',
    'skinpack' => '皮肤包',
    'personadurable' || 'persona' => '装扮',
    _ => '其他内容',
  };
  bool get mod => ['附加包', '资源包', '混搭包'].contains(_label);
  bool matches(String query) =>
      query.isEmpty ||
      (_aliases[id.toLowerCase()]?.keywords.contains(query) ?? false) ||
      '$title $creator $id $type $label ${packIds.join(' ')}'
          .toLowerCase()
          .contains(query);
}

// 礼包只提供归属。名称、版本和下载附件始终来自同一条独立商品记录。
List<AccountOffer> resolveOffers(List<AccountOffer> raw) {
  final bundles = raw.where((o) => o.bundle).toList();
  final names = <String, Set<String>>{};
  for (final b in bundles) {
    for (final id in b.packIds.where(validApplication)) {
      final titles = names.putIfAbsent(id, () => <String>{});
      if (b.title.isNotEmpty) titles.add(b.title);
    }
  }
  final result = <AccountOffer>[];
  final claimed = <String>{};
  final children = <String, AccountOffer>{};
  for (final o in raw.where((o) => !o.bundle)) {
    if (!o.mod || !o.completeIds) {
      result.add(o);
      continue;
    }
    final key = (o.packIds.toList()..sort()).join('/');
    final previous = children[key];
    // 同一套包有多个商品 ID 时，优先采用有完整包资料的条目。
    if (previous == null ||
        o.versions.length > previous.versions.length ||
        (o.versions.length == previous.versions.length &&
            o.id.compareTo(previous.id) < 0)) {
      children[key] = o;
    }
  }
  for (final o in children.values) {
    claimed.addAll(o.packIds);
    final parents = {for (final id in o.packIds) ...?names[id]};
    result.add(parents.isEmpty ? o : o._withBundles(parents));
  }
  for (final b in bundles) {
    final rest = b.packIds.difference(claimed);
    if (rest.isEmpty && b.completeIds) continue;
    claimed.addAll(rest.where(validApplication));
    result.add(
      b._withBundles({if (b.title.isNotEmpty) b.title}, remaining: rest),
    );
  }
  return result;
}

enum MatchState {
  installed('商城已装'),
  imported('第三方已装'),
  overlap('部分同 ID'),
  partial('部分下载'),
  recoverable('可恢复'),
  absent('本机未找到'),
  unknown('待核对');

  const MatchState(this._label);
  String get label => tr(_label);
  final String _label;
}

enum CatalogStatus {
  newer('有新版本'),
  current('版本相同'),
  older('商城版本较低'),
  mixed('版本有升有降'),
  unknown('版本待核对');

  const CatalogStatus(this._label);
  String get label => tr(_label);
  final String _label;
}

enum AccountFilter {
  mods('模组'),
  other('其它'),
  incomplete('未完整下载'),
  local('本机已有'),
  updates('可更新');

  const AccountFilter(this._label);
  String get label => tr(_label);
  final String _label;

  bool accepts(OfferMatch row) {
    if (row.inOther) return this == other;
    return switch (this) {
      mods => true,
      other => false,
      incomplete => const {
        MatchState.absent,
        MatchState.partial,
        MatchState.overlap,
        MatchState.recoverable,
      }.contains(row.state),
      local => row.complete,
      updates => row.hasUpdate,
    };
  }
}

class OfferMatch {
  final AccountOffer offer;
  final MatchState state;
  final List<Mod> groups;
  final TrashItem? restorable;
  bool get complete =>
      state == MatchState.installed || state == MatchState.imported;
  bool get hasImports =>
      state == MatchState.imported || state == MatchState.overlap;
  final WorldTemplate? localTemplate;
  OfferMatch(
    this.offer,
    this.state,
    this.groups,
    this.restorable, [
    this.localTemplate,
  ]);

  Mod? get _local => groups.length == 1 ? groups.single : restorable?.mod;
  String get title {
    if (offer.alias != null) return offer.displayName;
    final m = _local;
    if (m != null &&
        m.name.isNotEmpty &&
        (offer.bundle ||
            offer.bundleNames.isNotEmpty && m.source == Source.market ||
            offer.title.isEmpty)) {
      return m.name;
    }
    return offer.displayName;
  }

  String get creator {
    if (!offer.bundle && offer.creator.isNotEmpty) return offer.creator;
    for (final part in _local?.parts ?? const <Pack>[]) {
      final by = RegExp(
        r'^(?:by\s+|作者\s*[:：]\s*)([^\r\n]+)',
        caseSensitive: false,
      ).firstMatch(part.description.trim());
      if (by != null) return by[1]!.trim();
    }
    return '';
  }

  String get label => offer.bundle
      ? (_local == null
            ? tr('礼包')
            : _local!.pair
            ? '附加包'
            : _local!.type)
      : offer.label;
  bool matches(String q) =>
      offer.matches(q) ||
      '$title $creator $label ${offer.bundleNames.join(" ")}'
          .toLowerCase()
          .contains(q);

  late final List<PackComparison> comparisons = [
    for (final id in offer.packIds) _compare(id),
  ];

  PackComparison _compare(String id) {
    final matches = groups
        .expand((g) => g.parts)
        .where((p) => p.id.toLowerCase() == id);
    final local = matches.length == 1 ? matches.first : null;
    final remote = offer.versions[id];
    final sameKind =
        local == null || remote?.kind == null || remote?.kind == local.kind;
    return (
      id: id,
      kind: local?.kind ?? remote?.kind,
      local: localTemplate?.version ?? local?.version,
      remote: sameKind ? remote?.version : null,
    );
  }

  // 只改变库的展示分组，不能让世界模板走普通模组安装流程。
  bool get inOther =>
      (!offer.mod && !offer.template) ||
      state == MatchState.unknown ||
      needsVersionReview;
  bool get hasUpdate => status == CatalogStatus.newer;
  bool get needsVersionReview =>
      complete &&
      (status == CatalogStatus.unknown || status == CatalogStatus.mixed);
  late final CatalogStatus status = _compareVersions();

  CatalogStatus _compareVersions() {
    if (!complete || comparisons.isEmpty || !offer.completeIds) {
      return CatalogStatus.unknown;
    }
    var higher = false, lower = false;
    for (final pair in comparisons) {
      if (pair.local == null || pair.remote == null) {
        return CatalogStatus.unknown;
      }
      final order = comparePackVersions(pair.remote!, pair.local!);
      if (order > 0) higher = true;
      if (order < 0) lower = true;
    }
    if (higher && lower) return CatalogStatus.mixed;
    if (lower) return CatalogStatus.older;
    return higher ? CatalogStatus.newer : CatalogStatus.current;
  }

  String versionLine({required bool cached}) {
    final names = <String>{
      for (final pair in comparisons)
        if (pair.local != null) pair.local!,
    };
    final releases = <String>{
      for (final pair in comparisons)
        if (pair.remote != null) pair.remote!,
    };
    final label = cached ? tr('上次同步') : tr('商城');
    final both =
        names.length == 1 &&
        releases.length == 1 &&
        status != CatalogStatus.unknown;
    if (both) {
      if (status == CatalogStatus.current) return 'v${names.single}';
      return tr("本机 v{0}  →  {1} v{2}", [names.single, label, releases.single]);
    }
    if (localTemplate == null &&
        groups.isEmpty &&
        releases.length == 1 &&
        comparisons.every((p) => p.remote != null)) {
      return '$label v${releases.single}';
    }
    if (status == CatalogStatus.unknown || status == CatalogStatus.current) {
      return names.length == 1 ? 'v${names.single}' : '';
    }
    return status.label;
  }
}

// 同名商品、不同包版本和组合包都可能存在。只用明确的包 ID 做匹配。
class OfferIndex {
  final Map<String, List<Mod>> _installed = {};
  final Map<String, List<TrashItem>> _removed = {};
  final Set<String> _hidden;
  final List<WorldTemplate> templates;
  final bool scanned;
  OfferIndex(
    Iterable<Mod> mods,
    Iterable<TrashItem> trash,
    this._hidden, {
    this.templates = const [],
    required this.scanned,
  }) {
    // 库只能与独立安装核对，不能把某个世界内的副本作为全局覆盖目标。
    for (final m in mods.where((m) => m.source.origin != null)) {
      for (final part in m.parts) {
        final folder = part.path == null
            ? ''
            : p.basename(part.path!).toLowerCase();
        for (final id in {
          part.id.toLowerCase(),
          if (m.source == Source.market && _guid.hasMatch(folder)) folder,
        }) {
          (_installed[id] ??= []).add(m);
        }
      }
    }
    for (final row in trash.where((e) => e.mod.source == Source.market)) {
      for (int i = 0; i < row.parts.length; i++) {
        final origin = row.origins[i].toLowerCase();
        for (final id in {
          row.parts[i].id.toLowerCase(),
          if (_guid.hasMatch(origin)) origin,
        }) {
          (_removed[id] ??= []).add(row);
        }
      }
    }
  }

  Iterable<OfferMatch> catalog(MarketSession session) sync* {
    yield* compareAll(session.offers);
    for (final bundle in session.resolvedBundles) {
      // 保留隐藏规则。礼包本身不借用其中某个模组的作者、版本或本机操作。
      if (compare(bundle) != null) {
        yield OfferMatch(bundle, MatchState.unknown, const [], null);
      }
    }
  }

  // 旧缓存可能只有礼包。用本机已配对的包划分模组，不推测未安装的内容。
  Iterable<OfferMatch> compareAll(Iterable<AccountOffer> offers) sync* {
    for (final o in offers) {
      if (!o.bundle || o.packIds.isEmpty) {
        final row = compare(o);
        if (row != null) yield row;
        continue;
      }
      final parts = <String?, Set<String>>{};
      for (final id in o.packIds) {
        final local = _installed[id] ?? const <Mod>[];
        final m =
            local.where((x) => x.source == Source.market).firstOrNull ??
            local.firstOrNull ??
            _removed[id]?.firstOrNull?.mod;
        (parts[m?.key] ??= <String>{}).add(id);
      }
      for (final ids in parts.values) {
        final row = compare(o._withBundles(o.bundleNames, remaining: ids));
        if (row != null) yield row;
      }
    }
  }

  OfferMatch? compare(AccountOffer offer) {
    if (offer.template) {
      final local = templates
          .where((t) => offer.packIds.contains(t.id))
          .firstOrNull;
      return OfferMatch(
        offer,
        local != null
            ? MatchState.installed
            : scanned && offer.completeIds
            ? MatchState.absent
            : MatchState.unknown,
        [],
        null,
        local,
      );
    }
    final groups = <String, Mod>{};
    final removed = <String, TrashItem>{};
    var found = 0, imported = 0, recoverable = 0;
    for (final id in offer.packIds) {
      if (_hidden.contains(id)) return null;
      final all = _installed[id] ?? const <Mod>[];
      final official = all.where((m) => m.source == Source.market).toList();
      final local = official.isEmpty ? all : official;
      if (local.isNotEmpty) {
        found++;
        if (official.isEmpty) imported++;
      }
      for (final m in local) {
        if (m.hidden(_hidden)) return null;
        groups[m.key] = m;
      }
      final old = _removed[id] ?? [];
      if (old.isNotEmpty) recoverable++;
      for (final row in old) {
        if (row.mod.hidden(_hidden)) return null;
        removed[row.folder] = row;
      }
    }
    final identifiable = !offer.incomplete && offer.packIds.isNotEmpty;
    final canRestore =
        identifiable &&
        found == 0 &&
        removed.length == 1 &&
        recoverable == offer.packIds.length;
    final state = imported > 0
        ? (identifiable && imported == offer.packIds.length
              ? MatchState.imported
              : MatchState.overlap)
        : found > 0
        ? (identifiable && found == offer.packIds.length
              ? MatchState.installed
              : MatchState.partial)
        : canRestore
        ? MatchState.recoverable
        : (identifiable &&
              scanned &&
              offer.mod &&
              offer.packIds.every(_guid.hasMatch))
        ? MatchState.absent
        : MatchState.unknown;
    return OfferMatch(
      offer,
      state,
      groups.values.toList(),
      canRestore ? removed.values.single : null,
    );
  }
}

typedef RequestMarket = Future<Json> Function(
  String op,
  String appId,
  String version,
);
Future<Json> _invoke(String operation, String appId, String version) async {
  const channel = MethodChannel('blockdock/windows');
  final result = await channel.invokeMethod<String>('marketplace', [
    operation,
    appId,
    version,
  ]);
  return jsonDecode(result!) as Json;
}

/// 刷新令牌由原生层持有，界面只接收授权状态和清单。用序号隔离各次请求。
class MarketSession extends ChangeNotifier {
  final RequestMarket call;
  MarketSession({this.call = _invoke});
  static String _newScope() {
    final random = Random.secure();
    return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
  }

  String _sessionKey = _newScope();
  String _playerKey = '';

  CacheRequest cacheRequest(AccountOffer item, String directory) {
    if (!canDownload(item)) throw Problem(tr('请先在线同步库，确认该商品可用。'));
    final ids = item.packIds.toList()..sort();
    final stable = ids.every(item.versions.containsKey);
    return CacheRequest(
      item.delivery,
      account: _playerKey.isEmpty ? _sessionKey : _playerKey,
      directory: directory,
      product: item.id,
      game: version,
      revision: jsonEncode([
        for (final id in ids)
          [id, item.versions[id]?.kind?.name, item.versions[id]?.version],
      ]),
      volatileScope: stable ? '' : _sessionKey,
    );
  }

  int _sequence = 0;
  Timer? _timer;
  String phase = 'idle', name = '', code = '', error = '';
  String appId = '', version = '1.26.71';
  String verificationPage = '';
  String get verificationAddress => switch (verificationPage) {
    'link' => 'www.microsoft.com/link',
    'device' => 'www.microsoft.com/devicelogin',
    _ => '',
  };
  String failureStage = '';
  int? xboxError;
  bool get xboxFailure => failureStage == 'user' || failureStage == 'xsts';

  String get failureTitle => switch (failureStage) {
    'reauth' => tr('需要重新验证微软账户'),
    'vault' => tr('本机登录记录不可用'),
    'renewal' => tr('自动续期暂未完成'),
    'user' => tr('Xbox 用户验证失败'),
    'xsts' => tr('Xbox 商城授权失败（XSTS）'),
    'discovery' => tr('基岩版服务地址验证失败'),
    'playfab' => tr('PlayFab 登录失败'),
    'bedrock' => tr('基岩版会话建立失败'),
    'inventory' => tr('读取库失败'),
    _ => tr('库尚未同步'),
  };

  // Xbox 官方 XErr 列表。未识别的编号保留给用户核对，不猜测具体原因。
  String get xboxAdvice => switch (xboxError) {
    0x8015dc03 => tr('请登录 Xbox 官网查看账号限制和申诉方式。'),
    0x8015dc05 => tr('请让家庭组织者检查 Xbox 家长控制设置。'),
    0x8015dc09 => tr('请用同一微软账号登录 Xbox 官网，按提示创建玩家档案。'),
    0x8015dc0a => tr('请登录 Xbox 官网查看并接受最新服务条款。'),
    0x8015dc0b => tr('Xbox 提示当前国家或地区无法使用此服务，请联系 Xbox 支持。'),
    0x8015dc0c => tr('请登录 Xbox 官网按提示完成年龄验证。'),
    0x8015dc0d => tr('请检查家庭组设置的可用时段。'),
    0x8015dc0e => tr('该账号需要加入微软家庭组，请联系家庭组织者。'),
    0x8015dc10 => tr('请在 Xbox 官网完成账号维护提示。'),
    _ => '',
  };
  bool connected = false, saved = false, renewable = false;
  String notice = '';
  DateTime? updated, _due;
  List<AccountOffer> offers = const [];
  // 独立模组已经全部解析的礼包保留一条归属记录，不参与安装和更新。
  List<AccountOffer> resolvedBundles = const [];
  Timer? _auto;
  int _failures = 0;
  String? _scope;
  bool get loading => const [
    'starting',
    'prompt',
    'xbox',
    'inventory',
    'renewing',
  ].contains(phase);
  bool get active => phase != 'idle';
  bool get canRefreshLibrary =>
      !loading && !reauthorize && (connected || renewable);
  bool get hasList => updated != null;
  bool get showingCache => hasList && phase != 'done';
  bool get reauthorize =>
      failureStage == 'reauth' ||
      (hasList && !connected && !renewable && !loading);

  void _readList(Json data) {
    final raw = (data['purchases'] as List)
        .cast<Json>()
        .map((row) => AccountOffer.parse(row, version: version))
        .toList();
    final parsed = resolveOffers(raw);
    final ids = {
      for (final o in parsed)
        if (o.mod && o.completeIds) ...o.packIds,
    };
    final seen = <String>{};
    resolvedBundles = [
      for (final b in raw)
        if (b.bundle &&
            b.completeIds &&
            b.packIds.every(ids.contains) &&
            seen.add(
              jsonEncode([
                b.displayName,
                b.creator,
                b.packIds.toList()..sort(),
              ]),
            ))
          b,
    ];
    parsed.sort((a, b) {
      final aMod = a.mod || a.template;
      final bMod = b.mod || b.template;
      if (aMod != bMod) return aMod ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    offers = parsed;
    updated = data['cachedAt'] is int
        ? DateTime.fromMillisecondsSinceEpoch(data['cachedAt'])
        : DateTime.now();
  }

  /// 启动和切换游戏目录时先加载当前目录的清单，再异步建立新的在线会话。
  Future<void> attach(String scope) async {
    if (_scope == scope) return;
    _scope = scope;
    _clear();
    appId = '';
    version = '1.26.71';
    final seq = _sequence;
    try {
      final data = await call('attach', scope, '');
      if (seq != _sequence) return;
      if (data['phase'] == 'cached') {
        appId = data['appId'] as String;
        version = data['version'] as String;
        saved = true;
        renewable = data['renewable'] == true;
        name = plain((data['name'] as String?) ?? '');
        if (data['purchases'] is List) _readList(data);
        if (renewable) {
          phase = 'renewing';
          notifyListeners();
          await _request('renew', seq);
          return;
        }
        phase = 'error';
        failureStage = 'reauth';
        error = tr('请重新授权微软账户以继续同步。');
      } else if (data['phase'] == 'error') {
        phase = 'error';
        failureStage = 'vault';
        error = data['message'] as String;
      }
    } on MissingPluginException {
      // 纯 Dart 预览不启用 Windows 账户服务。
    } catch (_) {
      if (seq != _sequence) return;
      phase = 'error';
      failureStage = 'vault';
      error = tr('无法载入已保存的账户，请检查本机数据目录。');
    }
    if (seq == _sequence) notifyListeners();
  }

  Future<void> login(String id, String game, {bool remember = false}) async {
    if (loading ||
        !validApplication(id) ||
        !RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,5}(\.\d{1,5})?$').hasMatch(game)) {
      return;
    }
    _clear();
    appId = id;
    version = game;
    phase = 'starting';
    notifyListeners();
    await _request(remember ? 'remember' : 'begin', _sequence);
  }

  bool canDownload(AccountOffer offer) =>
      phase == 'done' &&
      connected &&
      error.isEmpty &&
      offers.contains(offer) &&
      offer.direct;

  Future<void> refresh() =>
      _startSync(renew: !connected || phase == 'error' && renewable);

  Future<void> _startSync({required bool renew}) async {
    if (loading || (renew ? !renewable : !connected)) return;
    _auto?.cancel();
    _due = null;
    phase = renew ? 'renewing' : 'inventory';
    failureStage = error = '';
    xboxError = null;
    notifyListeners();
    await _request(renew ? 'renew' : 'sync', ++_sequence);
  }

  void _schedule(int seconds) {
    _auto?.cancel();
    final delay = Duration(seconds: seconds);
    _due = DateTime.now().add(delay);
    _auto = Timer(delay, () => _startSync(renew: true));
  }

  void resume() {
    if (_due != null && !DateTime.now().isBefore(_due!)) {
      unawaited(_startSync(renew: true));
    }
  }

  Future<void> _request(String op, int seq) async {
    try {
      final begin = op == 'begin' || op == 'remember';
      final data = await call(op, begin ? appId : '', begin ? version : '');
      if (seq != _sequence) return;
      final next = data['phase'] as String;
      if (!const [
        'starting',
        'prompt',
        'xbox',
        'renewing',
        'inventory',
        'done',
        'error',
      ].contains(next)) {
        throw const FormatException();
      }
      phase = next;
      verificationPage = next == 'prompt' ? data['page'] as String : '';
      code = next == 'prompt' ? data['code'] as String : '';
      if (next == 'prompt' && (verificationAddress.isEmpty || code.isEmpty)) {
        throw const FormatException();
      }
      if (data['name'] is String) name = plain(data['name']);
      if (data['renewable'] is bool) renewable = data['renewable'];
      if (data['saved'] is bool) saved = data['saved'];
      if (data['notice'] is String) notice = data['notice'];
      if (next == 'done') {
        final key = data['cacheScope'];
        _playerKey = key is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(key)
            ? key
            : '';
        _readList(data);
        connected = true;
        _failures = 0;
        error = failureStage = '';
        if (renewable) {
          final seconds = data['renewIn'] as int? ?? 3300;
          _schedule(seconds.clamp(15, 3600));
        }
      } else if (next == 'error') {
        error = data['message'] as String;
        failureStage = data['stage'] as String? ?? '';
        final value = data['xerr'];
        xboxError =
            xboxFailure && value is int && value >= 0 && value <= 0xffffffff
            ? value
            : null;
        connected = data['connected'] == true;
        if (failureStage == 'reauth') renewable = false;
      }
      if (loading) {
        _timer = Timer(
          const Duration(milliseconds: 550),
          () => _request('state', seq),
        );
      }
    } catch (_) {
      if (seq != _sequence) return;
      phase = 'error';
      code = verificationPage = '';
      error = tr('未能读取账户服务的返回结果，请重试。');
    }
    if (seq != _sequence) return;
    if (phase == 'error' && renewable) {
      const delays = [60, 120, 300, 900];
      _schedule(delays[_failures.clamp(0, delays.length - 1)]);
      _failures++;
    }
    notifyListeners();
  }

  void _clear() {
    _timer?.cancel();
    _auto?.cancel();
    _due = null;
    _failures = 0;
    _sequence++;
    _playerKey = '';
    _sessionKey = _newScope();
    phase = 'idle';
    connected = saved = renewable = false;
    code = verificationPage = name = error = failureStage = notice = '';
    xboxError = null;
    offers = const [];
    resolvedBundles = const [];
    updated = null;
  }

  Future<void> logout({bool forget = true}) async {
    _clear();
    final seq = _sequence;
    notifyListeners();
    try {
      final data = await call(forget ? 'logout' : 'cancel', '', '');
      if (seq != _sequence || data['phase'] != 'error') return;
      error = data['message'] as String;
    } catch (_) {
      if (seq != _sequence) return;
      error = tr('未确认本机登录记录已清除，请重试。');
    }
    failureStage = 'vault';
    phase = 'error';
    notifyListeners();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }
}
