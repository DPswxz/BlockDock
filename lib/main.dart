import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart'
    show compute, ComputeCallback, mapEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'art.dart';
import 'i18n.dart';
import 'delivery.dart';
import 'installer.dart';
import 'model.dart';
import 'market.dart';
import 'mods.dart';
import 'offer_covers.dart';
import 'offer_sizes.dart';
import 'replacement_dialog.dart';
import 'sizes.dart';
import 'shelf.dart';
import 'storage.dart';
import 'widgets.dart';
import 'world_import.dart';
import 'world_writer.dart';

part 'actions.dart';
part 'account.dart';
part 'cloud_view.dart';
part 'offer_download.dart';
part 'views.dart';
part 'dialogs.dart';

// 仅可注入方块仓的公开客户端标识。桌面程序中的值可被读取。
void main() => runApp(
  const BlockDock(
    publicClientId: String.fromEnvironment('BLOCKDOCK_CLIENT_ID'),
  ),
);

// 每个后台 isolate 都独立初始化语言，保持错误提示与界面一致。
FutureOr<R> _runLocalized<Q, R>((ComputeCallback<Q, R>, Q, String) args) {
  appLanguage = args.$3;
  return args.$1(args.$2);
}

Future<R> _compute<Q, R>(ComputeCallback<Q, R> work, Q input) =>
    compute(_runLocalized<Q, R>, (work, input, appLanguage));

class BlockDock extends StatefulWidget {
  const BlockDock({
    super.key,
    this.dataHome,
    this.publicClientId = '',
    this.fetchContent,
    this.contentLength,
    this.isGameRunning = gameRunning,
    this.sendWorldImport = requestWorldImport,
    this.openGame = requestGameLaunch,
  });
  final bool Function() isGameRunning;
  final bool Function() openGame;
  final bool Function(String) sendWorldImport;
  final FetchContent? fetchContent;
  final Future<int?> Function(Uri)? contentLength;
  final String? dataHome;
  final String publicClientId;
  @override
  State<BlockDock> createState() => _BlockDockState();
}

class _BlockDockState extends State<BlockDock> {
  String get languagePath =>
      p.join(widget.dataHome ?? Preferences.defaultHome, 'language.json');
  @override
  void initState() {
    super.initState();
    appLanguage = _loadLanguage();
    unawaited(_setTitle());
  }

  String _loadLanguage() {
    final system = WidgetsBinding
        .instance
        .platformDispatcher
        .locale
        .languageCode
        .toLowerCase();
    final initial = languageNames.containsKey(system) ? system : 'en';
    try {
      if (!File(languagePath).existsSync()) {
        // 首次启动才按 Windows 语言初始化，之后沿用已保存的选择。
        saveJson(languagePath, {'language': initial});
      } else {
        final code = readObject(languagePath)['language'];
        if (code is String && languageNames.containsKey(code)) return code;
      }
    } catch (_) {
      // 配置损坏或目录只读时保留原文件，本次仍按系统语言启动。
    }
    return initial;
  }

  Future<void> _setTitle() async {
    try {
      await _native.invokeMethod<void>('language', appLanguage);
    } on MissingPluginException {
      /* 测试或不带原生标题栏的平台。 */
    } on PlatformException {
      /* 原生标题保持不变。 */
    }
  }

  bool setLanguage(String code) {
    if (!languageNames.containsKey(code)) return false;
    if (code != appLanguage) {
      setState(() => appLanguage = code);
      unawaited(_setTitle());
    }
    try {
      saveJson(languagePath, {'language': code});
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: tr('方块仓'),
    debugShowCheckedModeBanner: false,
    locale: Locale(appLanguage, appLanguage == 'zh' ? 'CN' : null),
    supportedLocales: const [Locale('zh', 'CN'), Locale('ja'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: switch (appLanguage) {
        'ja' => 'Yu Gothic UI',
        'en' => 'Segoe UI',
        _ => 'Microsoft YaHei UI',
      },
      fontFamilyFallback: const ['Microsoft YaHei', 'Segoe UI', 'SimHei'],
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        onPrimary: bg,
        surface: panel,
        onSurface: ink,
        secondary: accent,
        outline: edge,
      ),
      dividerColor: edge,
      dividerTheme: const DividerThemeData(color: edge, thickness: 1, space: 1),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(4),
        thumbColor: WidgetStatePropertyAll(dim.withValues(alpha: .55)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: box(
          const Color(0xff343434),
          border: const Color(0xff525252),
          radius: 7,
        ),
        textStyle: font(12.5),
        constraints: const BoxConstraints(maxWidth: 390),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: const Color(0xff171718),
        hintStyle: font(13, dim),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: round(9),
          borderSide: const BorderSide(color: edge),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: round(9),
          borderSide: const BorderSide(color: edge),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: round(9),
          borderSide: const BorderSide(color: accent),
        ),
      ),
    ),
    home: Home(
      publicClientId: widget.publicClientId,
      dataHome: widget.dataHome,
      fetchContent: widget.fetchContent,
      contentLength: widget.contentLength,
      isGameRunning: widget.isGameRunning,
      sendWorldImport: widget.sendWorldImport,
      openGame: widget.openGame,
    ),
  );
}

const _native = MethodChannel('blockdock/windows');
typedef _Scan = ({
  List<Layout> choices,
  Layout? layout,
  List<WorldTemplate> templates,
  StoreStamp? stamp,
  bool storeScanned,
  List<World> worlds,
  World? world,
  Library lib,
  bool playing,
});
_Scan _scan((String?, String?, String) input) {
  final choices = Layout.detect();
  final root = input.$1;
  Layout? layout = choices.where((d) => d.account == root).firstOrNull;
  if (layout == null && root != null && Directory(root).existsSync()) {
    layout = Layout.custom(root);
    choices.add(layout);
  }
  layout ??= choices.firstOrNull;
  final worlds = layout?.listWorlds() ?? <World>[];
  final selected =
      worlds.where((w) => w.path == input.$2).firstOrNull ?? worlds.firstOrNull;
  return (
    choices: choices,
    layout: layout,
    stamp: layout == null
        ? null
        : libraryStamp(
            layout,
            selected?.path,
            Preferences(input.$3).trashRoot(layout),
          ),
    storeScanned: storeReadable(layout?.store),
    templates: layout == null ? [] : WorldTemplate.scan(layout),
    worlds: worlds,
    world: selected,
    lib: layout?.scan(selected) ?? Library([], {}, []),
    playing: gameRunning(),
  );
}

PresetPlan _checkPreset((Layout, NewWorld) args) =>
    NewWorld.checkPreset(args.$1, args.$2.packs, template: args.$2.template);

// 预设只记录包引用。仅在它们唯一指向一个可用模板时预选该模板。
({List<Pack> packs, String? path}) _presetTemplates(
  (List<WorldTemplate>, StackSet) args,
) {
  final (templates, preset) = args;
  final packs = <Pack>[];
  final matches = <String>{};
  for (final t in templates) {
    final defaults = World.read(t.path).config;
    for (final pack in t.packs([])) {
      if (preset.find(pack.kind, pack.id)?.version != pack.version) continue;
      packs.add(pack);
      if (defaults.find(pack.kind, pack.id)?.version == pack.version) {
        matches.add(t.path);
      }
    }
  }
  final path = matches.length == 1 ? matches.single : null;
  return (
    packs: packs,
    path: templates.any((t) => t.path == path && t.canCreate) ? path : null,
  );
}

Library _readLib((Layout, World) args) => args.$1.scan(args.$2);
void _apply((Preferences, Layout, World, StackSet) args) =>
    args.$1.apply(args.$2, args.$3, args.$4);
InstallBatch _prepareFiles(
  (Layout, List<String>, Set<String>?, Set<String>?) args,
) => prepareInstall(args.$1, args.$2, expected: args.$3, target: args.$4);
List<Pack> _commitFiles((InstallBatch, Preferences, InstallMode?) args) =>
    args.$1.commit(args.$2, mode: args.$3);
void _cleanFiles(InstallBatch batch) => batch.dispose();
String _create((Layout, NewWorld) args) => args.$2.create(args.$1);
String _exportWorld((Layout, NewWorld, String) args) =>
    args.$2.exportForImport(args.$1, args.$3);
Future<String> _archive((Preferences, World) args) =>
    backupWorld(args.$1, args.$2);
Future<SharePlan> _inspectShare((Layout, Mod) args) =>
    SharePlan.inspect(args.$1, args.$2);
Future<String?> _commitShare((Layout, SharePlan) args) =>
    args.$2.commit(args.$1);
RemovalPlan _inspectRemoval((Layout, Mod) args) =>
    RemovalPlan.inspect(args.$1, args.$2);
void _remove((Layout, Preferences, RemovalPlan) args) =>
    args.$3.commit(args.$1, args.$2);
void _purge((Layout, Preferences, TrashItem) args) =>
    args.$3.purge(args.$1, args.$2);
void _restore((Layout, Preferences, TrashItem) args) =>
    args.$3.restore(args.$1, args.$2);

class Home extends StatefulWidget {
  const Home({
    super.key,
    this.publicClientId = '',
    this.dataHome,
    this.fetchContent,
    this.contentLength,
    this.isGameRunning = gameRunning,
    this.sendWorldImport = requestWorldImport,
    this.openGame = requestGameLaunch,
  });
  final bool Function() isGameRunning;
  final bool Function() openGame;
  final bool Function(String) sendWorldImport;
  final FetchContent? fetchContent;
  final Future<int?> Function(Uri)? contentLength;
  final String? dataHome;
  final String publicClientId;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final AppLifecycleListener lifecycle;
  final search = TextEditingController();
  final accountSearch = TextEditingController();
  final accountScroll = ScrollController();
  bool showAccount = false;
  _ShelfTab shelfTab = _ShelfTab.library;
  bool get inLibrary => shelfTab == _ShelfTab.library;
  ModOrigin? installedOrigin;
  bool _accountHidden = false;
  SizeOrder _accountOrder = SizeOrder.normal;
  OfferSizeCache? _sizeCache;
  OfferCovers? _covers;
  int _sizeGeneration = 0;
  bool _waitingForSizes = false;
  AccountFilter offerFilter = AccountFilter.mods;
  final market = MarketSession();
  CatalogTransfer? _transfer;
  // 下载阶段只更新进度文字，保留底层列表、缩略图和滚动位置。
  final _downloadProgress = ValueNotifier<String>('');
  StoreStamp? _localStamp;
  bool _storeScanned = false;
  bool _comparingLocal = false;

  bool _reportUpdates = false;
  // 增量同步复用未变的商品对象。手动刷新获取新对象，可重试之前失败的请求。
  final _sizedOffers = Expando<bool>();
  bool _pendingSizes = false;
  final _linkChecks = <AccountOffer, int>{};
  // 只有用户主动选择使用浏览器登录，才对这次设备代码请求打开一次网页。
  bool _openVerification = false;
  void _marketChanged() {
    if (!market.hasList || market.scope != _covers?.scope) {
      _covers?.dispose();
      _covers = null;
    }
    if (_openVerification && market.phase != 'starting') {
      _openVerification = false;
      if (mounted &&
          showAccount &&
          inLibrary &&
          market.phase == 'prompt' &&
          market.verificationAddress.isNotEmpty &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(accountPage(market.verificationPage));
      }
    }
    if (market.phase != 'done') {
      ++_sizeGeneration;
      _waitingForSizes = false;
    }
    _linkChecks.removeWhere(
      (item, status) => status == -1 || !market.offers.contains(item),
    );
    // 切换目录期间先等待本机索引就绪，防止两个目录的清单混用。
    if (market.scope != (layout?.key ?? '0000000000000000')) return;
    market.localizeInstalled(library, templates);
    if (showAccount && market.hasList) _bindSizeCache(layout?.key);
    repaint();
    _pendingSizes = market.phase == 'done' && !showAccount;
    if (market.phase == 'done' && showAccount) unawaited(prepareOfferSizes());
  }

  void _bindSizeCache(String? key) {
    final scope = key ?? '0000000000000000';
    if (_sizeCache?.scope != scope || _sizeCache?.game != market.version) {
      _sizeCache = OfferSizeCache(prefs.home, scope, market.version);
    }
  }

  Shelf shelf = Shelf.empty;
  Kind orderKind = Kind.resource;
  final orderScroll = ScrollController();
  final libraryScroll = ScrollController();
  Preferences prefs = Preferences(Preferences.defaultHome);
  List<Layout> choices = [];
  Layout? layout;
  List<World> worlds = [];
  World? world;
  bool playing = false;
  bool _creatingWorld = false;
  String? initError;
  List<WorldTemplate> templates = [];
  Library library = Library([], {}, []);
  StackSet draft = StackSet();
  String? category;
  bool largestFirst = false;
  Map<String, int?> sizes = {};
  int _generation = 0;
  Future<void> measurePacks({StoreStamp? previous}) async {
    final id = ++_generation;
    final paths = <String>{
      for (final pack in library.packs) ?pack.path,
      if (showAccount) ...[
        for (final item in shelf.restorable)
          for (final part in item.parts) ?part.path,
        for (final template in templates) template.path,
      ],
    }.toList();
    final totals = <String, int?>{};
    final current = _localStamp;
    if (previous != null && current != null) {
      final changed = {...previous.keys, ...current.keys}
        ..removeWhere((key) => previous[key] == current[key]);
      // 清单或目录变更时只重算涉及的包；模板内的子包也会影响模板总容量。
      for (final path in paths) {
        if (sizes[path] != null &&
            current.containsKey(path) &&
            !changed.any((key) => key == path || p.isWithin(path, key))) {
          totals[path] = sizes[path];
        }
      }
      paths.removeWhere(totals.containsKey);
    }
    if (paths.isNotEmpty) totals.addAll(await _compute(scanSizes, paths));
    if (id == _generation && mounted) repaint(() => sizes = totals);
  }

  int filter = 0;
  bool hiddenView = false;
  final _notice = ValueNotifier<String?>(null);
  final _fileHover = ValueNotifier<bool?>(null);
  Timer? _noticeTimer;
  String? busy = tr('正在读取游戏目录');
  bool get dirty => world != null && !world!.config.same(draft);
  bool get editable => world != null && world!.error == null;
  Mods get groups =>
      Mods(library, include: [if (world != null) world!.config, draft]);

  @override
  void initState() {
    super.initState();
    market.addListener(_marketChanged);
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (!mounted || busy != null) return;
        try {
          final running = widget.isGameRunning();
          if (running != playing) repaint(() => playing = running);
        } on Problem {
          // 仅更新状态提示。写入前仍会独立检查游戏进程。
        }
      },
      onExitRequested: () async {
        if (busy != null || _creatingWorld) return AppExitResponse.cancel;
        return await discard() ? AppExitResponse.exit : AppExitResponse.cancel;
      },
    );
    _native.setMethodCallHandler((call) async {
      if (!mounted) return;
      final ready =
          busy == null &&
          initError == null &&
          ModalRoute.of(context)?.isCurrent == true;
      if (call.method == 'dragEnter') {
        _fileHover.value = ready ? call.arguments == true : null;
        return;
      }
      if (call.method == 'dragLeave' || call.method == 'drop') {
        _fileHover.value = null;
      }
      if (call.method == 'drop' && ready) {
        await addFiles(List<String>.from(call.arguments));
      }
    });
    load();
  }

  @override
  void dispose() {
    _transfer?.cancel();
    _covers?.dispose();
    _noticeTimer?.cancel();
    _notice.dispose();
    _fileHover.dispose();
    _downloadProgress.dispose();
    lifecycle.dispose();
    market.removeListener(_marketChanged);
    market.dispose();
    _native.setMethodCallHandler(null);
    orderScroll.dispose();
    libraryScroll.dispose();
    search.dispose();
    accountSearch.dispose();
    accountScroll.dispose();
    super.dispose();
  }

  void repaint([VoidCallback? change]) {
    if (mounted) setState(change ?? () {});
  }

  void top(ScrollController scroll) {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void resetFilter() {
    search.clear();
    filter = 0;
    category = null;
    hiddenView = false;
    top(libraryScroll);
    top(orderScroll);
  }

  Future<void> load() async {
    try {
      prefs = Preferences.load(widget.dataHome ?? Preferences.defaultHome);
      await refresh(root: prefs.account, selected: prefs.world);
      initError = null;
    } catch (e) {
      initError = e.toString();
    } finally {
      repaint(() => busy = null);
    }
  }

  Future<void> refresh({
    String? root,
    String? selected,
    bool keep = false,
    bool keepFilters = false,
    bool incremental = false,
  }) async {
    final previous = incremental ? _localStamp : null;
    final data = await _compute(_scan, (
      root ?? layout?.account,
      selected ?? world?.path,
      prefs.home,
    ));
    if (!mounted) return;
    final preserve = keep && dirty;
    if (preserve &&
        (data.world?.path != world?.path ||
            !world!.config.same(data.world!.config))) {
      throw Problem(tr('世界文件已变更。请先将当前调整保存为预设，再刷新。'));
    }
    final index = showAccount && data.layout != null
        ? await _compute(_readShelf, (data.layout!, prefs, data.lib))
        : Shelf.empty;
    if (!mounted) return;
    final switched = data.layout?.account != layout?.account;
    if (switched) {
      _accountHidden = false;
      accountSearch.clear();
      offerFilter = AccountFilter.mods;
    }
    await market.attach(data.layout?.key ?? '0000000000000000');
    if (!mounted) return;
    if (showAccount) _bindSizeCache(data.layout?.key);
    repaint(() {
      shelf = index;
      choices = data.choices;
      layout = data.layout;
      worlds = data.worlds;
      world = data.world;
      _localStamp = data.stamp;
      _storeScanned = data.storeScanned;
      templates = data.templates;
      library = data.lib;
      market.localizeInstalled(library, templates);
      playing = data.playing;
      if (!preserve) {
        draft = world?.config.copy() ?? StackSet();
        if (!keepFilters) resetFilter();
      }
    });
    final measurement = measurePacks(previous: switched ? null : previous);
    if (showAccount) {
      await measurement;
      if (switched && market.phase == 'done') unawaited(prepareOfferSizes());
    }
  }

  Future<void> work(String label, Future<void> Function() task) async {
    if (busy != null) return;
    repaint(() => busy = label);
    try {
      await task();
    } catch (e) {
      if (mounted) await message(tr('操作未完成'), e.toString());
    } finally {
      repaint(() => busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final slim = size.width < 1110;
    late final mods = groups;
    late final visibility = _visibility(mods.list);
    final pad = slim ? 14.0 : 22.0;
    return Scaffold(
      body: Stack(
        children: [
          if (initError != null)
            Center(
              child: SizedBox(
                width: 490,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    txt(tr('读取失败'), 20, ink, bold),
                    gap(12),
                    note(initError!, color: red),
                    gap(14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        action(
                          tr('打开配置目录'),
                          Icons.folder_open_rounded,
                          () => open(prefs.home),
                        ),
                        gap(10),
                        action(tr('重新读取'), Icons.refresh, load, primary: true),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            Row(
              children: [
                sidebar(slim),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(pad),
                    child: showAccount
                        ? accountCenter(slim)
                        : Column(
                            children: [
                              banner(
                                size.height < 685
                                    ? 98
                                    : size.height < 770
                                    ? 120
                                    : 144,
                              ),
                              gap(slim ? 14 : 18),
                              Expanded(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      flex: 55,
                                      child: libraryPane(
                                        slim,
                                        mods.list,
                                        visibility,
                                      ),
                                    ),
                                    gap(slim ? 12 : 18),
                                    Expanded(
                                      flex: 45,
                                      child: orderPane(
                                        slim,
                                        mods,
                                        visibility.hidden,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          noticeBar(),
          if (busy == null && initError == null)
            Positioned.fill(
              child: ValueListenableBuilder<bool?>(
                valueListenable: _fileHover,
                builder: (context, valid, _) =>
                    valid != null && ModalRoute.isCurrentOf(context) == true
                    ? fileDropOverlay(valid, playing: playing)
                    : const SizedBox.shrink(),
              ),
            ),
          if (busy != null) ...[
            const ModalBarrier(dismissible: false, color: Color(0x89101010)),
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 18,
                ),
                decoration: box(tile, border: edge, radius: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox.square(
                      dimension: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    ),
                    gap(13),
                    Flexible(
                      child: _transfer == null
                          ? txt(busy!, 14, ink, bold)
                          : ValueListenableBuilder<String>(
                              valueListenable: _downloadProgress,
                              builder: (_, progress, _) =>
                                  txt(progress, 14, ink, bold),
                            ),
                    ),
                    if (_transfer != null) ...[
                      gap(12),
                      action(
                        tr('取消下载'),
                        Icons.close_rounded,
                        () => _transfer?.cancel(),
                        quiet: true,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
