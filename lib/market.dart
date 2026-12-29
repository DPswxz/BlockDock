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
  final String id, _originalTitle, type, creator;
  final Map<String, String> titles;
  String get title => localizedName(titles, _originalTitle);
  final Set<String> packIds, skinIds;
  final Map<String, CatalogPack> versions;
  final bool incomplete;
  final CatalogDelivery delivery;
  final Uri? thumbnail;
  final Set<AccountOffer> _bundles;
  Set<String> get bundleNames => {
    for (final parent in _bundles)
      if (parent.title.isNotEmpty) parent.title,
  };
  // 平台版本记录会与附送模组共享包 ID。只匹配整条平台标题，
  // 不按 Durable 关键字过滤正常模组、礼包或 PersonaDurable 装扮。
  static final _platformTitle = RegExp(
    r'^minecraft for .+ durable(?: v?\d+(?:\.\d+)*)?$',
    caseSensitive: false,
  );
  bool get _platformRecord =>
      _platformTitle.hasMatch(_originalTitle) ||
      titles.values.any(_platformTitle.hasMatch);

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
    this._originalTitle,
    this.titles,
    this.type,
    this.creator,
    this.packIds,
    this.skinIds,
    this.versions,
    this.incomplete,
    this.delivery,
    this.thumbnail, [
    this._bundles = const {},
  ]);
  AccountOffer _withBundles(
    Set<AccountOffer> parents, {
    Set<String>? remaining,
  }) => AccountOffer._(
    id,
    _originalTitle,
    titles,
    type,
    creator,
    remaining == null ? packIds : Set.unmodifiable(remaining),
    skinIds,
    versions,
    incomplete,
    delivery,
    thumbnail,
    Set.unmodifiable(parents),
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
    final titles = PackText.fromJson(item['titles']).translations;
    return AccountOffer._(
      read('id'),
      read('name'),
      Map.unmodifiable(titles),
      read('type'),
      read('creator'),
      Set.unmodifiable(ids),
      Set.unmodifiable(skins),
      read('type').toLowerCase().contains('bundle')
          ? const {}
          : _catalogVersions(item, ids),
      raw.isEmpty || raw.any((v) => v.trim().isEmpty),
      CatalogDelivery.read(item, version),
      coverUri(item['thumbnail']),
    );
  }
  // 同一商品有社区译名和商城译名。别名只参与展示与搜索，不影响包匹配或版本判断。
  static const _aliases = {
    '5f790e2c-51d8-4765-bfd0-ca52c1e0f05f': (
      title: '更多生物群系  Biomes O’ Plenty',
      keywords: "更多生物群系 更多生物群落 丰盛的生物群落 biomes o' plenty biomes o’ plenty biomes o plenty biomes o'plenty",
    ),
  };
  String? get alias => _aliases[id.toLowerCase()]?.title;
  String get displayName {
    final preferred = alias;
    if (appLanguage == 'ja' && nameTranslation(titles, 'ja') != null) {
      return title;
    }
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
      '$_originalTitle ${titles.values.join(' ')} $creator $id $type $label ${packIds.join(' ')}'
          .toLowerCase()
          .contains(query);
}

// 礼包只提供归属。名称、版本和下载附件始终来自同一条独立商品记录。
List<AccountOffer> resolveOffers(List<AccountOffer> raw) {
  final bundles = raw.where((o) => o.bundle).toList();
  final bundlesById = <String, Set<AccountOffer>>{};
  for (final b in bundles) {
    if (b.title.isEmpty) continue;
    for (final id in b.packIds.where(validApplication)) {
      (bundlesById[id] ??= {}).add(b);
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
    final parents = {for (final id in o.packIds) ...?bundlesById[id]};
    result.add(parents.isEmpty ? o : o._withBundles(parents));
  }
  for (final b in bundles) {
    final rest = b.packIds.difference(claimed);
    if (rest.isEmpty && b.completeIds) continue;
    claimed.addAll(rest.where(validApplication));
    result.add(b._withBundles({if (b.title.isNotEmpty) b}, remaining: rest));
  }
  return result;
}

enum MatchState {
  installed('商城已装'),
  imported('外部已装'),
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
  incomplete('未下载'),
  local('已安装'),
  updates('可更新'),
  other('其它');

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

  // 世界与账户页共用包 ID。礼包、装扮等没有独立模组的条目只隐藏商品本身。
  late final Set<String> visibilityIds = _visibilityIds();

  Set<String> _visibilityIds() {
    if (offer.mod || offer.template || (offer.bundle && groups.isNotEmpty)) {
      final ids = <String>{
        ...offer.packIds.where(validApplication),
        for (final mod in groups)
          for (final part in mod.parts) part.id,
      };
      if (ids.isNotEmpty) return ids;
    }
    return {if (offer.id.isNotEmpty) 'offer:${offer.id}'};
  }

  bool hidden(Set<String> ids) => visibilityIds.any(ids.contains);

  Mod? get _local => groups.length == 1 ? groups.single : restorable?.mod;
  String get title {
    final m = _local;
    // 只有礼包记录时，展示具体的本地模组名，不能用礼包标题覆盖子项。
    if (offer.bundle && m != null && m.name.isNotEmpty) return m.name;
    if (offer.alias != null) return offer.displayName;
    if (nameTranslation(offer.titles, appLanguage) != null) return offer.title;
    // 旧缓存只存了一个名称，优先从匹配的本地文件中补齐当前语言。
    final localNames = localTemplate?.localizedNames ?? m?.localizedNames;
    final localTitle = localTemplate?.title ?? m?.name;
    if (localTitle != null && localTitle.isNotEmpty) {
      if (localNames != null &&
          nameTranslation(localNames, appLanguage) != null) {
        return localTitle;
      }
      if (offer.title.isEmpty ||
          (offer.titles.isEmpty &&
              offer._bundles.isNotEmpty &&
              m?.source == Source.market) ||
          (appLanguage != 'zh' &&
              nameTranslation(offer.titles, 'en') == null &&
              localNames != null &&
              nameTranslation(localNames, 'en') != null)) {
        return localTitle;
      }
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
            ? tr('附加包')
            : _local!.type)
      : offer.label;
  bool matches(String q) =>
      offer.matches(q) ||
      offer._bundles.any((b) => b.matches(q)) ||
      '$title $creator $label'.toLowerCase().contains(q);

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

// 隐藏清单按整套模组归并，目录 UUID、清单 UUID 和配套包共用同一状态。
// 仅用于显示和隐藏，不把世界内的副本当作可更新的商城安装。
class HiddenEntry {
  final ids = <String>{};
  Mod? local;
  OfferMatch? item;
  bool matches(String q, Map<String, String> categories) =>
      (local?.matchesSearch(q, categories) ?? false) ||
      (item?.matches(q) ?? false);
}

class ModVisibility {
  final _index = <String, HiddenEntry>{};
  final hidden = <String>{};
  final entries = <HiddenEntry>[];

  ModVisibility(
    Iterable<Mod> local,
    Iterable<OfferMatch> offers,
    Set<String> stored,
  ) {
    for (final m in local) {
      final group = _link({
        for (final part in m.parts) part.id,
        if (m.source == Source.market)
          for (final part in m.parts)
            if (part.path != null && validApplication(p.basename(part.path!)))
              p.basename(part.path!).toLowerCase(),
      });
      group.local ??= m;
    }
    for (final row in offers) {
      if (row.visibilityIds.isEmpty) continue;
      final group = _link(row.visibilityIds);
      group.item ??= row;
    }
    hidden.addAll(expand(stored));
    entries.addAll(
      _index.values.toSet().where((entry) => entry.ids.any(hidden.contains)),
    );
  }

  HiddenEntry _link(Set<String> ids) {
    final matches = ids
        .map((id) => _index[id])
        .whereType<HiddenEntry>()
        .toSet();
    final group = matches.firstOrNull ?? HiddenEntry();
    for (final other in matches.skip(1)) {
      group.ids.addAll(other.ids);
      group.local ??= other.local;
      group.item ??= other.item;
    }
    group.ids.addAll(ids);
    for (final id in group.ids) {
      _index[id] = group;
    }
    return group;
  }

  Set<String> expand(Set<String> keys) => {
    for (final key in keys) ...?_index[key]?.ids,
    ...keys,
  };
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
        final row = compare(o._withBundles(o._bundles, remaining: ids));
        if (row != null) yield row;
      }
    }
  }

  OfferMatch? compare(AccountOffer offer) {
    // 其它内容仅按商品标识管理，不能借用同包 ID 模组的图标、容量或隐藏状态。
    if (!offer.mod && !offer.template && !offer.bundle) {
      return OfferMatch(offer, MatchState.unknown, const [], null);
    }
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
  final DateTime Function() _clock;
  MarketSession({this.call = _invoke, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  // 只在用户打开侧栏时检查，不设定时轮询。手动操作可以跳过普通间隔。
  static const _interval = Duration(minutes: 5);
  DateTime? _checkAfter, _limitedUntil;
  bool _checking = false, _compareRequested = false;
  bool get rateLimited => _limitedUntil?.isAfter(_clock()) ?? false;
  Map<String, AccountOffer> _originals = const {};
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
  String phase = 'idle', name = '', code = '', _error = '';
  String get error => nativeText(_error);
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
  String _notice = '';
  String get notice => nativeText(_notice);
  DateTime? updated;
  bool _renewingSession = false, _syncRequested = false;
  List<AccountOffer> offers = const [];
  final _titlesById = <String, AccountOffer?>{};

  // 商城只补充展示用的译名。只接受唯一商品，保留原清单用于分类和安装校验。
  void localizeInstalled(Library library, List<WorldTemplate> templates) {
    for (final pack in library.packs) {
      if (pack.source != Source.market) continue;
      final offer = _titlesById[pack.id];
      pack.useStoreTitles(offer != null && offer.mod ? offer.titles : null);
    }
    for (final template in templates) {
      final offer = _titlesById[template.id];
      template.useStoreTitles(
        offer != null && offer.template ? offer.titles : null,
      );
    }
  }

  // 独立模组已经全部解析的礼包保留一条归属记录，不参与安装和更新。
  List<AccountOffer> resolvedBundles = const [];
  Timer? _auto;
  int _failures = 0;
  String? _scope;
  String? get scope => _scope;
  bool get loading => const [
    'starting',
    'prompt',
    'xbox',
    'inventory',
    'renewing',
  ].contains(phase);
  bool get active => phase != 'idle';
  bool get canRefreshLibrary =>
      !loading && !reauthorize && !rateLimited && (connected || renewable);
  bool get hasList => updated != null;
  bool get showingCache => hasList && phase != 'done';
  bool get reauthorize =>
      failureStage == 'reauth' ||
      (hasList && !connected && !renewable && !loading);

  void _readList(Json data) {
    // 只复用原生层按当前玩家、商品和包集合精确核对过的资料。
    final reused = _checking && data['reused'] is List
        ? (data['reused'] as List).cast<String>().toSet()
        : const <String>{};
    final originals = <String, AccountOffer>{};
    final raw = (data['purchases'] as List)
        .cast<Json>()
        .map((row) {
          final id = row['id'];
          final old = reused.contains(id) ? _originals[id] : null;
          final item = old ?? AccountOffer.parse(row, version: version);
          if (id is String) originals[id] = item;
          return item;
        })
        // 缓存和在线清单统一在礼包归并、包匹配、统计和搜索之前过滤。
        .where((offer) => !offer._platformRecord)
        .toList();
    final parsed = resolveOffers(raw);
    // 礼包归并会生成展示对象。父礼包、子包和原商品都未变时也保留原对象，
    // 正在进行的安装、已经检查过的附件都不会因其它商品变化而失效。
    if (reused.isNotEmpty) {
      final before = {for (final o in offers) o.id: o};
      for (var i = 0; i < parsed.length; i++) {
        final item = parsed[i];
        final old = before[item.id];
        if (old != null &&
            reused.contains(item.id) &&
            identical(item.delivery, old.delivery) &&
            setEquals(item.packIds, old.packIds) &&
            setEquals(item._bundles, old._bundles)) {
          parsed[i] = old;
        }
      }
    }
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
                b._originalTitle,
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
    _originals = originals;
    offers = parsed;
    _titlesById.clear();
    for (final offer in parsed) {
      if (!offer.completeIds || (!offer.mod && !offer.template)) continue;
      for (final id in offer.packIds) {
        _titlesById.update(id, (_) => null, ifAbsent: () => offer);
      }
    }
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
          phase = 'cached';
          notifyListeners();
          await _renewSession();
          return;
        }
        phase = 'error';
        failureStage = 'reauth';
        _error = '请重新授权微软账户以继续同步。';
      } else if (data['phase'] == 'error') {
        phase = 'error';
        failureStage = 'vault';
        _error = data['message'] as String;
      }
    } on MissingPluginException {
      // 纯 Dart 预览不启用 Windows 账户服务。
    } catch (_) {
      if (seq != _sequence) return;
      phase = 'error';
      failureStage = 'vault';
      _error = '无法载入已保存的账户，请检查本机数据目录。';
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

  Future<void> refresh({bool compare = false}) async {
    if (!canRefreshLibrary) return;
    if (compare && (_checkAfter?.isAfter(_clock()) ?? false)) return;
    if (_renewingSession || _checking) {
      // 原生桥同一时刻只处理一个请求。多次点击合并，手动刷新优先。
      if (compare) {
        if (!_checking) _compareRequested = true;
      } else {
        _syncRequested = true;
      }
      return;
    }
    if (compare && phase == 'done' && connected) {
      _checking = true;
      _auto?.cancel();
      await _request('check', ++_sequence);
      return;
    }
    // 清单接口错误不代表登录失效。原生层收到 401 时才续期重试。
    final renew = !connected;
    _auto?.cancel();
    phase = renew ? 'renewing' : 'inventory';
    failureStage = _error = '';
    xboxError = null;
    notifyListeners();
    await _request(renew ? 'renew' : 'sync', ++_sequence);
  }

  void _schedule(int seconds) {
    _auto?.cancel();
    _auto = Timer(Duration(seconds: seconds), _renewSession);
  }

  Future<void> _renewSession() async {
    if (!renewable || loading || _renewingSession) return;
    _renewingSession = true;
    await _request('renewSession', ++_sequence);
  }

  Future<void> _request(String op, int seq) async {
    var nextRenewal = 3300;
    try {
      final begin = op == 'begin' || op == 'remember';
      final data = await call(op, begin ? appId : '', begin ? version : '');
      if (seq != _sequence) return;
      final next = data['phase'] as String;
      if ((_renewingSession && next == 'renewing') ||
          (_checking && next == 'checking')) {
        _timer = Timer(
          const Duration(milliseconds: 550),
          () => _request('state', seq),
        );
        return;
      }
      if (_renewingSession && next == 'ready') {
        _renewingSession = false;
        final previousName = name;
        final requested = _syncRequested || _compareRequested;
        final compare = !_syncRequested;
        _syncRequested = _compareRequested = false;
        if (data['name'] is String) name = plain(data['name']);
        if (data['notice'] is String) _notice = data['notice'];
        saved = data['saved'] == true;
        renewable = data['renewable'] == true;
        connected = true;
        failureStage = _error = '';
        _failures = 0;
        // 缓存清单没有下载链接，直至用户主动同步才允许直装。
        if (phase != 'done') phase = 'cached';
        if (renewable) {
          _schedule((data['renewIn'] as int? ?? 3300).clamp(15, 3600));
        }
        if (requested) {
          await refresh(compare: compare);
          return;
        }
        if (phase != 'done' || name != previousName) notifyListeners();
        return;
      }
      if (_checking && next == 'unchanged') {
        _checking = false;
        _checkAfter = _clock().add(_interval);
        if (renewable) {
          _schedule((data['renewIn'] as int? ?? 3300).clamp(15, 3600));
        }
        // 没变化就不换清单、不写缓存、不通知界面重新探测文件大小。
        if (_syncRequested) {
          _syncRequested = false;
          await refresh();
        }
        return;
      }
      _renewingSession = _compareRequested = false;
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
      if (data['notice'] is String) _notice = data['notice'];
      if (next == 'done') {
        final key = data['cacheScope'];
        _playerKey = key is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(key)
            ? key
            : '';
        _readList(data);
        _checkAfter = _clock().add(_interval);
        connected = true;
        _failures = 0;
        _error = failureStage = '';
        if (renewable) {
          final seconds = data['renewIn'] as int? ?? 3300;
          _schedule(seconds.clamp(15, 3600));
        }
      } else if (next == 'error') {
        _error = data['message'] as String;
        if (data['limited'] == true) {
          _limitedUntil = _clock().add(_interval);
          _error = '商城请求受限，已暂停同步 5 分钟（HTTP 429）。';
        }
        failureStage = data['stage'] as String? ?? '';
        nextRenewal = (data['renewIn'] as int? ?? 3300).clamp(15, 3600);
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
      _error = '未能读取账户服务的返回结果，请重试。';
    }
    if (seq != _sequence) return;
    if (phase == 'error') {
      _checkAfter = _clock().add(_interval);
      _checking = _compareRequested = _renewingSession = _syncRequested = false;
    } else if (_checking && phase == 'done') {
      _checking = false;
      if (_syncRequested) {
        _syncRequested = false;
        await refresh();
        return;
      }
    }
    if (phase == 'error' &&
        renewable &&
        connected &&
        failureStage == 'inventory') {
      _schedule(nextRenewal);
    } else if (phase == 'error' && renewable && rateLimited) {
      _schedule(_interval.inSeconds);
    } else if (phase == 'error' && renewable) {
      const delays = [60, 120, 300, 900];
      _schedule(delays[_failures.clamp(0, delays.length - 1)]);
      _failures++;
    }
    notifyListeners();
  }

  void _clear() {
    _timer?.cancel();
    _auto?.cancel();
    _checking = _compareRequested = _renewingSession = _syncRequested = false;
    _checkAfter = _limitedUntil = null;
    _originals = const {};
    _failures = 0;
    _sequence++;
    _playerKey = '';
    _sessionKey = _newScope();
    phase = 'idle';
    connected = saved = renewable = false;
    code = verificationPage = name = _error = failureStage = _notice = '';
    xboxError = null;
    offers = const [];
    _titlesById.clear();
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
      _error = data['message'] as String;
    } catch (_) {
      if (seq != _sequence) return;
      _error = '未确认本机登录记录已清除，请重试。';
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
