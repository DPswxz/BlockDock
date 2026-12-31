import 'i18n.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'model.dart';

// 仅控制界面上的先后顺序，模组主包、文件路径和世界引用仍用原有顺序。
const packDisplayOrder = [Kind.resource, Kind.behavior];

Iterable<T> _resourcesFirst<T>(
  Iterable<T> items,
  Kind? Function(T) kind,
) sync* {
  yield* items.where((item) => kind(item) == Kind.resource);
  yield* items.where((item) => kind(item) != Kind.resource);
}

extension PackDisplay on Iterable<Pack> {
  Iterable<Pack> get resourcesFirst => _resourcesFirst(this, (p) => p.kind);
}

extension ComparisonDisplay on Iterable<PackComparison> {
  Iterable<PackComparison> get resourcesFirst =>
      _resourcesFirst(this, (p) => p.kind);
}

const bg = Color(0xff141414),
    rail = Color(0xff1d1d1e),
    panel = Color(0xff242425),
    tile = Color(0xff303032),
    edge = Color(0xff414143),
    ink = Color(0xfffaf7ef),
    muted = Color(0xffc4c1b9),
    dim = Color(0xff979492),
    accent = Color(0xffffbb4a),
    accentPanel = Color(0xff48351e),
    diamond = Color(0xff84d6ff),
    copper = Color(0xffffc582),
    peach = Color(0xffffab69),
    red = Color(0xffff8567);
BorderRadius round([double n = 10]) =>
    BorderRadius.circular((n * .36).floorToDouble());
BoxDecoration box(Color fill, {Color? border, double radius = 10}) =>
    BoxDecoration(
      color: fill,
      borderRadius: round(radius),
      border: border == null ? null : Border.all(color: border),
    );
TextStyle font(
  double size, [
  Color color = ink,
  FontWeight weight = FontWeight.w400,
]) => TextStyle(fontSize: size, fontWeight: weight, color: color, height: 1.34);
Widget txt(
  String s, [
  double size = 14,
  Color color = ink,
  FontWeight weight = FontWeight.w400,
]) => Text(
  s,
  style: font(size, color, weight),
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
);
const med = FontWeight.w500, bold = FontWeight.w600, heavy = FontWeight.w700;
Widget gap(double n) => SizedBox(width: n, height: n);
Widget sym(IconData icon, [double size = 18, Color color = muted]) =>
    Icon(icon, size: size, color: color);
Widget hint(String message, Widget child) => Tooltip(
  message: message,
  waitDuration: const Duration(milliseconds: 370),
  child: child,
);

Widget fileDropOverlay(bool valid, {required bool playing}) {
  final color = valid ? accent : red;
  return IgnorePointer(
    key: const ValueKey('file-drop-overlay'),
    child: ColoredBox(
      color: const Color(0x99101010),
      child: Container(
        margin: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .06),
          border: Border.all(color: color, width: 3),
          borderRadius: round(16),
        ),
        alignment: Alignment.center,
        child: Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 24),
            decoration: BoxDecoration(
              color: panel,
              borderRadius: round(12),
              border: Border(top: BorderSide(color: color, width: 4)),
              boxShadow: const [
                BoxShadow(color: Color(0x66000000), offset: Offset(0, 5)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                sym(
                  valid ? Icons.move_to_inbox_rounded : Icons.block_rounded,
                  44,
                  color,
                ),
                gap(10),
                txt(valid ? tr('松开即可安装模组') : tr('不支持此文件'), 21, ink, heavy),
                gap(8),
                txt(
                  tr('.mcaddon  .mcpack  .zip  或含 manifest.json 的文件夹'),
                  13,
                  muted,
                ),
                if (valid && playing) ...[
                  gap(10),
                  txt(tr('安装前请先保存并退出游戏。'), 13, peach),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class Tap extends StatelessWidget {
  const Tap(
    this.child,
    this.onTap, {
    this.fill = Colors.transparent,
    this.line,
    this.padding = EdgeInsets.zero,
    this.radius = 9,
    this.tip = '',
    super.key,
  });
  final Widget child;
  final VoidCallback? onTap;
  final Color fill;
  final Color? line;
  final EdgeInsetsGeometry padding;
  final double radius;
  final String tip;
  @override
  Widget build(BuildContext context) {
    final item = Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: round(radius),
        side: line != null ? BorderSide(color: line!) : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: round(radius),
        hoverColor: const Color(0x15ffdebd),
        splashColor: const Color(0x22ffbb4a),
        child: Padding(padding: padding, child: child),
      ),
    );
    final framed = fill == accent || fill == tile || fill == accentPanel;
    final face = framed
        ? DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: fill == accent
                      ? const Color(0xffffdf94)
                      : const Color(0x22ffffff),
                  width: 2,
                ),
                left: BorderSide(
                  color: fill == accent
                      ? const Color(0xffffcf74)
                      : const Color(0x0effffff),
                ),
                right: const BorderSide(color: Color(0x42000000)),
                bottom: BorderSide(
                  color: fill == accent
                      ? const Color(0xffa65a18)
                      : const Color(0x60000000),
                  width: 3,
                ),
              ),
            ),
            child: item,
          )
        : item;
    return tip.isEmpty ? face : hint(tip, face);
  }
}

Widget fitLabel(Widget label) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.centerLeft,
  child: label,
);

class DockSwitch extends StatelessWidget {
  const DockSwitch({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title, subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    const width = 60.0, height = 32.0;
    const outline = BorderSide(color: bg, width: 2);
    final track = GestureDetector(
      onHorizontalDragUpdate: (details) {
        final next = details.localPosition.dx >= width / 2;
        if (next != value) onChanged(next);
      },
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: [
            Positioned.fill(
              top: 4,
              child: Container(
                decoration: const BoxDecoration(
                  border: Border.fromBorderSide(outline),
                ),
                child: Container(
                  alignment: value
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  padding: const EdgeInsets.only(left: 12, right: 8),
                  decoration: BoxDecoration(
                    color: value ? accent : edge,
                    border: const Border(
                      top: BorderSide(color: Color(0x44ffffff), width: 2),
                      bottom: BorderSide(color: Color(0x40000000), width: 2),
                    ),
                  ),
                  child: value
                      ? const SizedBox(
                          width: 2,
                          height: 12,
                          child: ColoredBox(color: bg),
                        )
                      : Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            border: Border.all(color: muted, width: 2),
                          ),
                        ),
                ),
              ),
            ),
            AnimatedAlign(
              duration: const Duration(milliseconds: 130),
              curve: Curves.easeOut,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 32,
                height: height,
                decoration: const BoxDecoration(
                  color: ink,
                  border: Border.fromBorderSide(outline),
                ),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: dim, width: 4)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return MergeSemantics(
      child: Semantics(
        toggled: value,
        child: Tap(
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    txt(title, 14, ink, bold),
                    gap(2),
                    Text(subtitle, style: font(12.5, muted)),
                  ],
                ),
              ),
              gap(12),
              track,
            ],
          ),
          () => onChanged(!value),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          fill: tile,
          radius: 6,
        ),
      ),
    );
  }
}

Widget action(
  String label,
  IconData icon,
  VoidCallback? onTap, {
  bool primary = false,
  Color? color,
  double height = 36,
  bool wide = false,
  bool compact = false,
  bool quiet = false,
  bool loading = false,
  String tip = '',
}) {
  final fg = onTap == null
      ? dim
      : color ?? (primary ? const Color(0xff311c09) : ink);
  return Tap(
    SizedBox(
      height: height,
      child: Row(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading)
            SizedBox.square(
              dimension: 17,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          else
            sym(icon, 17, fg),
          gap(7),
          Flexible(child: fitLabel(txt(label, 13, fg, bold))),
        ],
      ),
    ),
    loading ? null : onTap,
    tip: tip,
    fill: quiet
        ? Colors.transparent
        : primary && onTap != null
        ? accent
        : tile,
    radius: 9,
    padding: EdgeInsets.symmetric(
      horizontal: compact
          ? 6
          : quiet
          ? 8
          : 13,
    ),
  );
}

Widget square(
  IconData icon,
  String tip,
  VoidCallback? tap, {
  Color color = muted,
  double size = 30,
  double iconSize = 17,
  Color fill = Colors.transparent,
}) => Tap(
  SizedBox.square(
    dimension: size,
    child: Center(child: sym(icon, iconSize, tap == null ? dim : color)),
  ),
  tap,
  tip: tip,
  fill: fill,
  radius: 7,
);
Widget badge(String name, Color color, {bool filled = true}) => Container(
  padding: EdgeInsets.symmetric(horizontal: filled ? 7 : 0, vertical: 2),
  decoration: box(
    filled ? color.withValues(alpha: .10) : Colors.transparent,
    radius: 5,
  ),
  child: txt(name, 11.5, color, bold),
);
Widget count(int n) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
  decoration: box(edge, radius: 6),
  child: txt('$n', 12, muted, bold),
);
Widget empty(IconData icon, String title, String detail) => Center(
  child: SingleChildScrollView(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          sym(icon, 30, dim),
          gap(10),
          txt(title, 14, ink, bold),
          gap(5),
          Text(detail, style: font(12.5, muted), textAlign: TextAlign.center),
        ],
      ),
    ),
  ),
);

// 游戏会覆盖同一路径的世界缩略图。重新扫描后只需重载已更新的图片。
class _WorldImage extends FileImage {
  final DateTime modified;
  const _WorldImage(super.file, this.modified);

  @override
  bool operator ==(Object other) =>
      other is _WorldImage && super == other && modified == other.modified;

  @override
  int get hashCode => Object.hash(super.hashCode, modified);
}

Widget art(
  String? path,
  double size, {
  bool resource = false,
  bool world = false,
  DateTime? modified,
}) {
  Widget fallback() => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: world
            ? [accentPanel, const Color(0xff45372c)]
            : resource
            ? [const Color(0xff3e4e56), const Color(0xff2d393e)]
            : [const Color(0xff694023), const Color(0xff423225)],
      ),
    ),
    child: sym(
      world
          ? Icons.landscape_rounded
          : resource
          ? Icons.view_in_ar_rounded
          : Icons.extension_rounded,
      size * .55,
      world
          ? accent
          : resource
          ? diamond
          : copper,
    ),
  );
  return ClipRRect(
    borderRadius: round(size / 5),
    child: path == null
        ? fallback()
        : Image(
            image: ResizeImage.resizeIfNeeded(
              (size * 3).round(),
              null,
              modified == null
                  ? FileImage(File(path))
                  : _WorldImage(File(path), modified),
            ),
            fit: BoxFit.cover,
            width: size,
            height: size,
            errorBuilder: (_, _, _) => fallback(),
          ),
  );
}

Widget iconFor(Pack pack, double size) =>
    art(pack.icon, size, resource: pack.kind == Kind.resource);

Widget tabs(
  List<String> labels,
  int selected,
  ValueChanged<int> changed, {
  bool expand = false,
}) => Container(
  padding: const EdgeInsets.all(3),
  decoration: box(bg.withValues(alpha: .70), radius: 9),
  child: Row(
    mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
    children: [
      for (int i = 0; i < labels.length; i++)
        flexIf(
          expand,
          Tap(
            Container(
              alignment: expand ? Alignment.center : null,
              padding: EdgeInsets.symmetric(
                horizontal: expand ? 4 : 12,
                vertical: 6,
              ),
              child: fitLabel(
                txt(
                  labels[i],
                  12.5,
                  selected == i ? accent : muted,
                  selected == i ? bold : med,
                ),
              ),
            ),
            () => changed(i),
            fill: selected == i ? const Color(0xff4c3820) : Colors.transparent,
            radius: 7,
          ),
        ),
    ],
  ),
);
Widget flexIf(bool enabled, Widget child) =>
    enabled ? Expanded(child: child) : child;

Widget pop<T>(
  List<(T, IconData, String, Color)> actions,
  ValueChanged<T> select, {
  String? label,
  IconData icon = Icons.more_horiz_rounded,
}) => PopupMenuButton<T>(
  tooltip: label ?? tr('更多操作'),
  color: tile,
  position: PopupMenuPosition.under,
  elevation: 10,
  shape: RoundedRectangleBorder(
    borderRadius: round(),
    side: const BorderSide(color: edge),
  ),
  onSelected: select,
  padding: EdgeInsets.zero,
  iconSize: 18,
  itemBuilder: (_) => [
    for (final entry in actions)
      PopupMenuItem(
        value: entry.$1,
        height: 39,
        child: Row(
          children: [
            sym(entry.$2, 17, entry.$4),
            gap(10),
            txt(entry.$3, 13, entry.$4),
          ],
        ),
      ),
  ],
  child: SizedBox(
    width: 28,
    height: 32,
    child: Center(child: sym(icon, 19, muted)),
  ),
);
Widget sheet(
  BuildContext context,
  String title,
  Widget body, {
  String? submit,
  VoidCallback? confirm,
  bool danger = false,
  IconData? submitIcon,
  double width = 440,
  Widget? extra,
}) => Dialog(
  backgroundColor: panel,
  surfaceTintColor: Colors.transparent,
  shape: RoundedRectangleBorder(
    borderRadius: round(17),
    side: const BorderSide(color: edge),
  ),
  child: Container(
    width: width,
    padding: const EdgeInsets.fromLTRB(23, 19, 23, 21),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: txt(title, 18, ink, heavy)),
            square(Icons.close_rounded, tr('关闭'), () => Navigator.pop(context)),
          ],
        ),
        gap(18),
        Flexible(child: SingleChildScrollView(child: body)),
        if (submit != null || extra != null) ...[
          gap(20),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              ?extra,
              const Spacer(),
              action(
                tr('取消'),
                Icons.close_rounded,
                () => Navigator.pop(context),
                quiet: true,
              ),
              gap(8),
              if (submit != null)
                action(
                  submit,
                  submitIcon ??
                      (danger
                          ? Icons.delete_outline_rounded
                          : Icons.check_rounded),
                  confirm,
                  color: danger ? red : null,
                  primary: !danger,
                ),
            ],
          ),
        ],
      ],
    ),
  ),
);
Widget field(String label, Widget child) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [txt(label, 12.5, muted, med), gap(7), child],
  ),
);
Widget note(String str, {Color color = muted}) =>
    Text(str, style: font(13, color).copyWith(height: 1.65));
String stamp(DateTime time) =>
    '${time.year}.${two(time.month)}.${two(time.day)}  ${two(time.hour)}:${two(time.minute)}';
String two(int value) => value.toString().padLeft(2, '0');

Widget hiddenToggle(
  bool hiddenView,
  int nHidden,
  bool slim,
  String backTip,
  VoidCallback onTap,
) => Tap(
  Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
    child: Row(
      children: [
        sym(
          hiddenView ? Icons.visibility_rounded : Icons.visibility_off_outlined,
          16,
          hiddenView ? accent : muted,
        ),
        gap(4),
        txt(
          hiddenView
              ? tr('返回')
              : slim
              ? '$nHidden'
              : tr("已隐藏 {0}", [nHidden]),
          12,
          hiddenView ? accent : muted,
          med,
        ),
      ],
    ),
  ),
  onTap,
  tip: hiddenView ? backTip : tr('查看已隐藏的模组'),
  fill: hiddenView ? accentPanel : Colors.transparent,
);
