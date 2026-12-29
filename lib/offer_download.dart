part of 'main.dart';

enum _OfferAction { website, game, owned, retry }

extension _OfferDownload on _HomeState {
  OfferSize? _capacity(OfferMatch row) =>
      offerSize(row, sizes, _sizeCache?.lookup(row.offer));

  // 只在刷新时准备整份清单，搜索、排序、切页和滚动不触发网络请求。
  // 对旧节点复用同一份 HEAD 响应判断链接状态，不再为大小重复请求。
  Future<void> prepareOfferSizes() async {
    if (!mounted || !showAccount || market.phase != 'done') return;
    final offers = market.offers;
    final snapshot = library;
    final generation = ++_sizeGeneration;
    final scope = layout?.key ?? '0000000000000000';
    _bindSizeCache(scope);
    final book = _sizeCache!;
    _linkChecks.removeWhere((_, status) => status == -1);
    final candidates = <AccountOffer, OfferMatch>{};
    final requests = <CacheRequest>[];
    for (final row in _accountMatches()) {
      final o = row.offer;
      if (_sizedOffers[o] == true ||
          (!o.mod && !o.template) ||
          o.bundle ||
          !o.delivery.available ||
          row.complete ||
          row.restorable != null ||
          !o.completeIds) {
        continue;
      }
      if (book.lookup(o) != null && !o.delivery.files.any(isLegacyAttachment)) {
        continue;
      }
      candidates[o] = row;
      if (market.canDownload(o)) requests.add(market.cacheRequest(o, scope));
    }
    final hits = requests.isEmpty
        ? const <Uri, int>{}
        : DownloadCache(prefs.home).lengths(requests);
    final headers = <Uri, AttachmentHead>{
      for (final hit in hits.entries) hit.key: (status: 200, bytes: hit.value),
    };
    final urls = <Uri>{};
    final checking = <AccountOffer>{};
    var waiting = false;
    for (final entry in candidates.entries) {
      final o = entry.key;
      final row = entry.value;
      final needSize = book.lookup(o) == null;
      final pending = o.delivery.files.where((f) => !hits.containsKey(f));
      if (needSize) {
        urls.addAll(pending);
        if (pending.isNotEmpty) waiting = true;
      }
      if (row.groups.isEmpty &&
          pending.any(isLegacyAttachment) &&
          !_linkChecks.containsKey(o) &&
          _direct(row)) {
        checking.add(o);
        urls.addAll(pending.where(isLegacyAttachment));
      }
    }
    bool current() =>
        mounted &&
        generation == _sizeGeneration &&
        identical(market.offers, offers) &&
        market.phase == 'done';
    if (urls.isNotEmpty) {
      repaint(() {
        _waitingForSizes = waiting;
        for (final o in checking) {
          _linkChecks[o] = -1;
        }
      });
      headers.addAll(
        await attachmentHeads(
          urls,
          head: widget.contentLength,
          current: current,
        ),
      );
    }
    if (!current()) return;
    var changed = false;
    for (final o in candidates.keys) {
      if (snapshot == library) _sizedOffers[o] = true;
      final total = attachmentTotal(o.delivery.files, headers);
      if (total != null && total != book.lookup(o)) {
        book.remember(o, total);
        changed = true;
      }
    }
    if (changed && (market.saved || market.renewable)) book.save();
    repaint(() {
      _waitingForSizes = false;
      for (final o in checking) {
        if (_linkChecks[o] != -1) continue;
        if (snapshot == library) {
          _linkChecks[o] = missingAttachment(o.delivery.files, headers) ?? 0;
        } else {
          _linkChecks.remove(o);
        }
      }
    });
  }

  // 显示的阻止原因与能否直装共用一次判断，避免把离线或缓存误报为缺少文件。
  ({String label, String detail})? _blocker(OfferMatch row) {
    final item = row.offer;
    ({String label, String detail}) reason(String label, String detail) =>
        (label: label, detail: detail);
    if (row.restorable != null) {
      return reason(tr('可从本机恢复'), tr('请先从回收站恢复整套文件。'));
    }
    if (market.loading) return reason(tr('正在同步'), tr('请等待本次同步完成。'));
    if (market.showingCache || !market.connected || market.error.isNotEmpty) {
      return reason(tr('当前为缓存'), tr('请先在线同步库。缓存不保存临时下载链接。'));
    }
    if (item.bundle) {
      return reason(tr('缺少独立商品资料'), tr('只有礼包记录，暂时无法核对模组版本或单独下载。'));
    }
    if (!item.delivery.available &&
        item.delivery.issue == DeliveryIssue.missing) {
      return reason(item.delivery.issue.label, item.delivery.reason);
    }
    if (item.template && row.localTemplate != null) {
      return reason(tr('本机模板'), tr('已找到本机模板。可在基岩版创建世界时选用，更新请在游戏内完成。'));
    }
    if (item.template && item.delivery.available && !item.direct) {
      return reason(tr('模板待核对'), tr('需要一份独立模板及完整的模板 ID 和版本。'));
    }
    if (!item.mod && !item.template) {
      return reason(tr('游戏内内容'), tr('此类内容请在基岩版中查看。'));
    }
    if (!item.completeIds) {
      return reason(tr('包 ID 不完整'), tr('商品没有完整的包标识，无法核对下载内容。'));
    }
    if (!item.delivery.available) {
      return reason(item.delivery.issue.label, item.delivery.reason);
    }
    if (!_storeScanned) {
      return reason(tr('商城目录不可用'), tr('未找到基岩版商城目录，请检查当前游戏目录。'));
    }
    if (library.warnings.isNotEmpty) {
      return reason(tr('本机扫描异常'), tr('本机有清单未能读取，请先检查读取提示。'));
    }
    if (row.groups.any((m) => !m.canRemove)) {
      return reason(tr('文件受保护'), tr('涉及开发目录或受保护的文件，请在对应的来源中检查更新。'));
    }
    if (row.state == MatchState.unknown || !market.canDownload(item)) {
      return reason(tr('需重新核对'), tr('暂时无法核对本机文件或库中记录，请重新同步。'));
    }
    final status = _linkChecks[item] ?? 0;
    if (status < 0) {
      return reason(tr('正在核对文件链接'), tr('正在向商城确认文件是否可用，不会下载模组。'));
    }
    if (status > 0) {
      return reason(
        tr("方块仓直装暂不可用 · HTTP {0}", [status]),
        MissingAttachment(status).message,
      );
    }
    return null;
  }

  bool _direct(OfferMatch row) => _blocker(row) == null;
  String _deliveryReason(OfferMatch row) =>
      _blocker(row)?.detail ?? tr('可直接安装。');

  Future<void> _downloadOptions(OfferMatch row) async {
    if (!mounted) return;
    final item = row.offer;
    final id = item.productId;
    final choice = await showDialog<_OfferAction>(
      context: context,
      builder: (ctx) => sheet(
        ctx,
        tr('下载方式'),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt(row.title, 16, ink, bold),
            gap(9),
            if (row.hasImports) ...[
              note(
                tr('本机已有相同 ID 的外部包。可点「本机详情」查看文件及版本。请勿直接删除正在使用的文件。'),
                color: ink,
              ),
              gap(9),
            ],
            note(_deliveryReason(row), color: peach),
            gap(14),
            note(tr('可以先用默认浏览器查看商品。只有选择下方的游戏入口才会启动基岩版，仍需在游戏内点击「下载」。')),
            gap(12),
            action(
              id.isEmpty ? tr('在浏览器中查看商城') : tr('在浏览器中查看商品'),
              Icons.open_in_new,
              () => Navigator.pop(ctx, _OfferAction.website),
              wide: true,
            ),
            gap(9),
            action(
              id.isEmpty ? tr('在游戏中打开已拥有') : tr('在游戏中打开商品'),
              Icons.sports_esports_outlined,
              () => Navigator.pop(ctx, _OfferAction.game),
              wide: true,
            ),
            if (id.isNotEmpty) ...[
              gap(9),
              action(
                tr('在游戏中打开已拥有'),
                Icons.inventory_2_outlined,
                () => Navigator.pop(ctx, _OfferAction.owned),
                wide: true,
              ),
            ],
            gap(12),
            note(tr('在游戏中下载完成后，请回到方块仓点击「刷新」。')),
            if ((_linkChecks[item] ?? 0) > 0 && !market.loading) ...[
              gap(5),
              action(
                tr('重试直装'),
                Icons.refresh_rounded,
                () => Navigator.pop(ctx, _OfferAction.retry),
                quiet: true,
                color: diamond,
              ),
            ],
          ],
        ),
        width: 465,
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == _OfferAction.retry) {
      if (!market.canDownload(item)) {
        return message(tr('请重新核对'), tr('商城资料已变化，请重新打开商品。'));
      }
      _linkChecks[item] = 0;
      return _downloadOffer(row);
    }
    final game = choice != _OfferAction.website;
    try {
      await _native.invokeMethod<void>(
        game ? 'offerGame' : 'offerWeb',
        choice == _OfferAction.owned ? '' : id,
      );
    } on PlatformException catch (e) {
      await message(
        tr('商城未打开'),
        e.message != null ? nativeText(e.message!) : tr('请检查游戏和默认浏览器的安装。'),
      );
    } catch (_) {
      await message(tr('商城未打开'), tr('请检查游戏和默认浏览器的安装。'));
    }
  }

  // 这是商城写入前唯一的确认窗口。只有明确提交后才会创建下载任务。
  Future<bool?> _reviewOffer(
    OfferMatch row,
    CatalogPlan plan,
    DownloadSelection cache,
    Future<int?> estimate,
  ) async {
    final item = row.offer;
    final title = item.template
        ? tr('确认安装世界模板')
        : !plan.replacing
        ? tr('确认安装')
        : plan.downgrade
        ? tr('确认降级并覆盖')
        : plan.adding
        ? tr('确认补齐配套包')
        : plan.update
        ? tr('确认更新')
        : tr('确认覆盖安装');
    final submit = cache.allCached
        ? (plan.downgrade
              ? tr('从缓存降级并覆盖')
              : plan.update
              ? tr('确认从缓存更新')
              : plan.replacing
              ? tr('确认从缓存覆盖')
              : tr('确认从缓存安装'))
        : !plan.replacing
        ? tr('确认下载并安装')
        : plan.downgrade
        ? tr('下载并降级覆盖')
        : plan.adding
        ? tr('确认下载并补齐')
        : plan.update
        ? tr('确认下载并更新')
        : tr('确认下载并覆盖');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => sheet(
        ctx,
        title,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(row.title, style: font(16, ink, bold)),
            gap(6),
            if (cache.cachedCount > 0) ...[
              txt(
                tr("可复用缓存 {0}  ·  {1} 个文件", [
                  sizeText(cache.cachedBytes),
                  cache.cachedCount,
                ]),
                13,
                diamond,
                bold,
              ),
              gap(6),
            ],
            if (cache.allCached)
              note(tr('本次下载 0 B，确认后直接校验并安装缓存文件。'))
            else ...[
              FutureBuilder<int?>(
                future: estimate,
                builder: (_, snapshot) {
                  final size = snapshot.connectionState == ConnectionState.done
                      ? sizeText(snapshot.data)
                      : tr('查询中…');
                  return txt(
                    tr("预计下载 {0}  ·  {1} 个文件", [
                      size,
                      cache.remaining.files.length,
                    ]),
                    13,
                    diamond,
                    bold,
                  );
                },
              ),
              gap(6),
              note(
                item.template
                    ? tr('尚未下载模板。确认后校验并自动安装。')
                    : tr('尚未下载模组。确认后只下载缺少的文件，校验通过后自动安装。'),
              ),
            ],
            if (item.skinIds.isNotEmpty) ...[
              gap(6),
              note(tr('只安装模组，附带的皮肤包由游戏管理。'), color: diamond),
            ],
            gap(14),
            if (item.template)
              note(
                tr("世界模板 v{0} · 仅写入商城模板目录，不会修改已有存档。游戏仍会核验使用权。", [
                  plan.comparisons.single.remote,
                ]),
              )
            else
              for (final pair in plan.comparisons.resourcesFirst)
                _catalogVersionCard(pair),
            if (plan.converting) ...[
              note(tr('同 ID 的外部包将移入回收站，改用商城文件。'), color: peach),
              gap(6),
            ],
            if (plan.downgrade)
              note(tr('部分商城版本低于本机，确认后会降级。'), color: red)
            else if (plan.unknown)
              note(tr('商城未提供完整版本。允许同版覆盖或升级，如果发现降级会自动停止。'), color: peach)
            else if (plan.replacing && !plan.update && !plan.adding)
              note(tr('版本相同，只有需要修复或重新安装时才需要下载。'), color: peach),
            if (plan.replacing) ...[
              if (plan.affected.isNotEmpty) ...[
                gap(6),
                note(
                  tr("使用中的世界  ·  {0}", [plan.affected.join("、")]),
                  color: ink,
                ),
              ],
              gap(6),
              note(tr('旧文件移至回收站。需要更新世界引用时会先备份，保留载入顺序和兼容的子包设置。')),
            ] else if (!item.template)
              note(tr('安装后不会自动启用，也不会修改世界。')),
          ],
        ),
        width: 555,
        extra: cache.cachedCount == 0
            ? null
            : action(
                tr('重新下载'),
                Icons.refresh_rounded,
                () => Navigator.pop(ctx, false),
                quiet: true,
                tip: tr('忽略本次缓存，重新核对下载量后再确认'),
              ),
        submit: submit,
        danger: plan.downgrade || plan.converting || plan.unknown,
        submitIcon: cache.allCached
            ? Icons.inventory_2_outlined
            : Icons.download_rounded,
        confirm: () => Navigator.pop(ctx, true),
      ),
    );
    return confirmed;
  }

  Widget _catalogVersionCard(PackComparison pair) {
    final delta = pair.local != null && pair.remote != null
        ? comparePackVersions(pair.remote!, pair.local!)
        : null;
    final (status, color) = switch (delta) {
      null when pair.local == null => (tr('新增'), accent),
      null => (tr('待核对'), peach),
      > 0 => (tr('可升级'), diamond),
      < 0 => (tr('将降级'), red),
      _ => (tr('版本相同'), muted),
    };
    Widget side(String title, String? value, Color tint) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          txt(title, 12, muted),
          gap(3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: txt(
              value == null
                  ? (title == tr('本机版本') ? tr('未安装') : tr('未提供'))
                  : 'v$value',
              18,
              tint,
              heavy,
            ),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: box(tile, border: edge),
      child: Column(
        children: [
          Row(
            children: [
              sym(
                pair.kind == Kind.resource
                    ? Icons.layers_outlined
                    : Icons.extension_outlined,
                17,
                pair.kind == Kind.resource ? diamond : copper,
              ),
              gap(7),
              Expanded(
                child: hint(
                  pair.id,
                  txt(
                    pair.kind?.label ?? tr("模组包 · {0}", [pair.id]),
                    13,
                    ink,
                    bold,
                  ),
                ),
              ),
              badge(status, color),
            ],
          ),
          gap(10),
          Row(
            children: [
              side(tr('本机版本'), pair.local, ink),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: sym(Icons.arrow_forward_rounded, 20, dim),
              ),
              side(tr('商城版本'), pair.remote, color),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _downloadOffer(
    OfferMatch row, {
    bool ignoreCache = false,
  }) async {
    final target = layout;
    if (target == null || busy != null) return;
    final item = row.offer;
    if (!_direct(row)) return _downloadOptions(row);
    void checkSession() {
      if (!mounted || layout != target || !_direct(row)) {
        throw Problem(tr('账号、游戏目录或商城资料已变更，请重新查看后再操作。'));
      }
      if (dirty && row.groups.isNotEmpty) {
        throw Problem(tr('请先应用当前调整，或将调整保存为预设并撤销后再替换文件。'));
      }
    }

    CatalogPlan? preview;
    late final DownloadSelection cache;
    await work(tr('正在核对安装条件'), () async {
      checkSession();
      if (row.comparisons.any(
        (pair) => pair.remote != item.versions[pair.id]?.version,
      )) {
        throw Problem(tr('商城与本机的包类型不一致，请先核对文件。'));
      }
      final plan = await _compute(
        item.template ? inspectWorldPlan : inspectCatalogPlan,
        (target, row.comparisons),
      );
      if (row.groups.isNotEmpty && !plan.replacing) {
        throw Problem(tr('本机包标识与商城不一致，请刷新本机记录。'));
      }
      checkSession();
      repaint(() => busy = tr('正在核对下载缓存'));
      cache = await DownloadCache(prefs.home)
          .inspect(market.cacheRequest(item, target.key), ignore: ignoreCache);
      checkSession();
      preview = plan;
    });
    final plan = preview;
    if (plan == null || !mounted) return;
    final estimate = cache.allCached
        ? Future<int?>.value(0)
        : estimateDownload(cache.remaining, head: widget.contentLength);
    final choice = await _reviewOffer(row, plan, cache, estimate);
    if (!mounted || busy != null || choice == null) return;
    if (!choice) return _downloadOffer(row, ignoreCache: true);
    var retry = false;
    await work(tr('正在核对下载目标'), () async {
      if ((await estimate ?? 0) + cache.cachedBytes > CatalogTransfer.limit) {
        if (mounted) {
          await message(tr('未开始下载'), tr('本次文件总量超过 1 GB 上限，请在游戏中安装。'));
        }
        return;
      }
      checkSession();
      await _compute(recheckCatalogPlan, (target, plan));
      checkSession();
      final job = CatalogTransfer();
      var receivedAll = false;
      repaint(() {
        _transfer = job;
        _downloadProgress.value = cache.cachedCount > 0
            ? tr('正在读取已验证的缓存')
            : tr('正在准备下载');
      });
      var last = -1;
      final timer = Stopwatch()..start();
      try {
        await job.run(
          item.delivery,
          fetch: widget.fetchContent,
          cache: cache,
          progress: (index, count, received, total) {
            final now = timer.elapsedMilliseconds;
            if (last >= 0 && now - last < 125 && received != total) return;
            last = now;
            final size = total > 0 ? ' / ${sizeText(total)}' : '';
            if (mounted && _transfer == job) {
              _downloadProgress.value = tr("下载 {0} / {1}  ·  {2}{3}", [
                index,
                count,
                sizeText(received),
                size,
              ]);
            }
          },
          install: (files) async {
            receivedAll = true;
            if (!mounted || layout != target || !market.canDownload(item)) {
              throw Problem(tr('账号、目录或库中记录已变更，已停止安装。'));
            }
            repaint(() {
              _transfer = null;
              busy = tr('正在校验包 ID、版本和配套文件');
            });
            if (item.template) {
              await _compute(installWorldPlan, (target, plan, files));
              return;
            }
            final result = await installChecked(
              files,
              purchase: (offer: item, plan: plan),
            );
            if (result == null) throw DownloadCancelled();
          },
        );
      } on DownloadCancelled {
        return;
      } on Problem catch (e) {
        if (e is MissingAttachment && market.offers.contains(item)) {
          _linkChecks[item] = e.status;
        }
        repaint(() => _transfer = null);
        final stored = cache.retained;
        if (stored > 0 && mounted) {
          final complete = stored == item.delivery.files.length;
          retry =
              await showDialog<bool>(
                context: context,
                builder: (ctx) => sheet(
                  ctx,
                  receivedAll ? tr('安装未完成') : tr('下载未完成'),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(row.title, 15, ink, bold),
                      gap(8),
                      note(e.message, color: peach),
                      gap(12),
                      note(
                        complete
                            ? tr('文件已缓存。重试时会先核对文件。需要从商城重新获取时，可在确认窗口选择「重新下载」。')
                            : tr("已缓存 {0} 个文件，重试时只下载缺少的部分。", [stored]),
                      ),
                    ],
                  ),
                  submit: complete ? tr('重试安装') : tr('重试下载'),
                  submitIcon: Icons.refresh_rounded,
                  confirm: () => Navigator.pop(ctx, true),
                ),
              ) ==
              true;
        } else {
          await message(
            receivedAll ? tr('安装未完成') : tr('下载未完成'),
            '${row.title}\n\n${e.message}',
          );
        }
        return;
      } finally {
        repaint(() => _transfer = null);
      }
      if (!mounted) return;
      await refresh(keep: true);
      final state = OfferIndex(
        groups.list,
        shelf.restorable,
        prefs.hidden,
        templates: templates,
        scanned: true,
      ).compare(item);
      if (state?.state != MatchState.installed) {
        throw Problem(tr('文件已写入，但未确认全部包，请刷新本机记录。'));
      }
      flash(tr(plan.update ? '「{0}」已更新' : '「{0}」已安装', [row.title]));
    });
    if (retry && mounted && market.canDownload(item) && target == layout) {
      _linkChecks[item] = 0;
      await _downloadOffer(row);
    }
  }
}
