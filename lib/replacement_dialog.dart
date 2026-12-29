import 'i18n.dart';

import 'package:material_ui/material_ui.dart';

import 'installer.dart';
import 'model.dart';
import 'widgets.dart';

/// 两步都只展示已解包的同一批清单。关闭任一窗口或按返回键均取消替换。
Future<InstallMode?> confirmReplacement(
  BuildContext context,
  InstallBatch batch, {
  String? product,
}) async {
  final mode = await showDialog<InstallMode>(
    context: context,
    builder: (ctx) => sheet(
      ctx,
      tr('版本对比'),
      _review(batch, product: product),
      width: 565,
      extra: action(
        tr('更新'),
        Icons.system_update_alt_rounded,
        batch.canUpdate ? () => Navigator.pop(ctx, InstallMode.update) : null,
        primary: true,
        tip: batch.canUpdate ? tr('下一步确认更新') : tr('至少一个包有新版本且没有降级时才可更新'),
      ),
      submit: tr('覆盖安装'),
      submitIcon: Icons.swap_horiz_rounded,
      danger: true,
      confirm: () => Navigator.pop(ctx, InstallMode.overwrite),
    ),
  );
  if (mode == null || !context.mounted) return null;
  final update = mode == InstallMode.update;
  final approved = await showDialog<bool>(
    context: context,
    builder: (ctx) => sheet(
      ctx,
      update
          ? tr('确认更新模组？')
          : batch.downgrade
          ? tr('确认降级并覆盖？')
          : tr('确认覆盖安装？'),
      _review(batch, product: product, finalStep: true),
      width: 520,
      submit: update
          ? tr('确认更新')
          : batch.downgrade
          ? tr('确认降级并覆盖')
          : tr('确认覆盖安装'),
      danger: !update,
      submitIcon: update
          ? Icons.system_update_alt_rounded
          : Icons.swap_horiz_rounded,
      confirm: () => Navigator.pop(ctx, true),
    ),
  );
  return approved == true ? mode : null;
}

Widget _review(InstallBatch batch, {String? product, bool finalStep = false}) {
  final converting = batch.incoming.any(
    (x) => batch.old[x.id] != null && batch.old[x.id]!.source != x.source,
  );
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (product != null) ...[
        Text(product, style: font(15, ink, bold)),
        gap(6),
      ],
      if (!finalStep) ...[
        note(tr('以下版本号来自包内的 manifest.json。商品名称中的数字可能不同。')),
        gap(12),
      ],
      for (final pack in batch.incoming.resourcesFirst)
        _comparison(
          pack,
          batch.old[pack.id],
          batch.changeFor(pack),
          compact: finalStep,
        ),
      if (converting) ...[
        note(tr('将把同 ID 的第三方包移入回收站，改用本次下载的商城文件。使用权由游戏核验。'), color: peach),
        gap(6),
      ],
      if (batch.downgrade)
        note(tr('有包比本机版本旧，覆盖安装会降级。'), color: red)
      else if (!batch.canUpdate)
        note(tr('已是相同版本。覆盖安装会重新写入整套文件。'), color: peach),
      gap(6),
      note(
        batch.affected.isEmpty
            ? tr('没有世界启用这套旧包。')
            : tr("使用中的世界  ·  {0}", [batch.affected.join("、")]),
        color: ink,
      ),
      gap(6),
      if (finalStep)
        note(tr('确认后会将旧包移入回收站。版本变化时，会备份并更新相关世界的包引用，保留载入顺序和子包设置。已存预设保留原版本。'))
      else
        note(tr('选择操作后还需确认一次。取消会清理临时文件，保留原包。')),
    ],
  );
}

Widget _comparison(
  Pack next,
  Pack? old,
  VersionChange change, {
  required bool compact,
}) {
  final (label, color) = switch (change) {
    VersionChange.newer => (tr('可升级'), diamond),
    VersionChange.same => (tr('版本相同'), muted),
    VersionChange.older => (tr('将降级'), red),
    VersionChange.added => (tr('新增'), accent),
  };
  Widget version(String title, Pack? pack, Color tint) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        txt(title, 12, muted),
        gap(3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: txt(
            pack == null ? tr('未安装') : 'v${pack.version}',
            compact ? 16 : 19,
            tint,
            heavy,
          ),
        ),
        if (!compact && pack != null) ...[
          gap(4),
          hint(pack.name, txt(pack.name, 12, muted)),
        ],
      ],
    ),
  );
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
    decoration: box(tile, border: edge),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            sym(
              next.kind == Kind.behavior
                  ? Icons.extension_outlined
                  : Icons.layers_outlined,
              17,
              next.kind == Kind.behavior ? copper : diamond,
            ),
            gap(7),
            Expanded(
              child: hint(
                next.name,
                txt('${next.kind.label}  ·  ${next.name}', 13, ink, bold),
              ),
            ),
            gap(8),
            badge(label, color),
          ],
        ),
        gap(10),
        Row(
          children: [
            version(tr('当前版本'), old, ink),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: sym(Icons.arrow_forward_rounded, 20, dim),
            ),
            version(tr('新版本'), next, color),
          ],
        ),
        if (!compact && old?.path != null) ...[
          gap(10),
          const Divider(height: 1),
          gap(8),
          SelectableText(
            '${old!.source.badgeLabel}  ·  ${old.path}',
            style: font(11, muted),
          ),
        ],
      ],
    ),
  );
}
