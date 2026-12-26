import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import '../theme/thick_shape.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 厚度下拉選單（標記種類、記一筆的種類與關聯地點）
// ══════════════════════════════════════════════════════════════════════════════
//
// 主欄位：選項圖示＋名稱＋向下箭頭；有 label 時名稱上方加一行小標題。
// 點一下在欄位正下方展開清單（不另開浮動選單），每項前有自己的圖示，
// 已選項淺青綠底、粗體、右側打勾；選完自動收起。
// 清單有最大高度，超出時可捲動；展開後若清單超出可視範圍，會自動捲到看得見。

class ThickDropdownItem<T> {
  const ThickDropdownItem({
    required this.value,
    required this.label,
    this.leading,
    this.key,
  });

  final T value;
  final String label;

  /// 名稱前的圖示（建議 32dp 左右）
  final Widget? leading;

  /// 測試用的 key（套在該選項的點擊區）
  final Key? key;
}

class ThickDropdownField<T> extends StatefulWidget {
  const ThickDropdownField({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.label,
    this.fieldKey,
    this.optionsKey,
    this.enabled = true,
    this.maxListHeight = 280,
  });

  final T value;
  final List<ThickDropdownItem<T>> items;
  final ValueChanged<T> onChanged;

  /// 欄位上方的小標題（例如「關聯地點（選填）」）
  final String? label;

  /// 主欄位點擊區的 key
  final Key? fieldKey;

  /// 展開清單的 key
  final Key? optionsKey;
  final bool enabled;
  final double maxListHeight;

  @override
  State<ThickDropdownField<T>> createState() => _ThickDropdownFieldState<T>();
}

class _ThickDropdownFieldState<T> extends State<ThickDropdownField<T>> {
  bool _open = false;
  final _listKey = GlobalKey();

  void _toggle() {
    setState(() => _open = !_open);
    if (_open) _revealList();
  }

  /// 展開動畫結束後，把整個清單捲進可視範圍（例如欄位在底部面板下緣時）
  void _revealList() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    Future.delayed(
        reduce ? Duration.zero : const Duration(milliseconds: 240), () {
      if (!mounted || !_open) return;
      final ctx = _listKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      Scrollable.ensureVisible(
        ctx,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _pick(T v) {
    setState(() => _open = false);
    if (v != widget.value) widget.onChanged(v);
  }

  ThickDropdownItem<T>? get _selected {
    for (final i in widget.items) {
      if (i.value == widget.value) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final selected = _selected;
    final fieldShape = ThickShape(
      side: BorderSide(
        color: _open ? p.primary : p.border,
        width: TmThickness.side,
      ),
      radius: TmRadius.field,
      bottomWidth: TmThickness.fieldBottom,
      bottomColor: _open ? p.primary : p.borderStrong,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: p.field,
          shape: fieldShape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: widget.fieldKey,
            onTap: widget.enabled ? _toggle : null,
            child: SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 3),
                child: Row(
                  children: [
                    if (selected?.leading != null) ...[
                      selected!.leading!,
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.label != null)
                            Text(
                              widget.label!,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: _open ? p.primary : p.muted,
                              ),
                            ),
                          Text(
                            selected?.label ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15.5),
                          ),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 250),
                      child: Icon(Icons.keyboard_arrow_down_rounded,
                          color: p.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: _listKey,
                  padding: const EdgeInsets.only(top: 8),
                  child: _OptionList<T>(
                    listKey: widget.optionsKey,
                    items: widget.items,
                    value: widget.value,
                    maxHeight: widget.maxListHeight,
                    onPick: _pick,
                  ),
                ),
        ),
      ],
    );
  }
}

class _OptionList<T> extends StatelessWidget {
  const _OptionList({
    required this.listKey,
    required this.items,
    required this.value,
    required this.maxHeight,
    required this.onPick,
  });

  final Key? listKey;
  final List<ThickDropdownItem<T>> items;
  final T value;
  final double maxHeight;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Container(
      key: listKey,
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: ShapeDecoration(
        color: p.field,
        shape: ThickShape(
          side: BorderSide(color: p.border, width: TmThickness.side),
          radius: TmRadius.field,
          bottomWidth: TmThickness.fieldBottom,
          bottomColor: p.borderStrong,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 9),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: [
          for (final item in items)
            _Option<T>(
              item: item,
              selected: item.value == value,
              onTap: () => onPick(item.value),
            ),
        ],
      ),
    );
  }
}

class _Option<T> extends StatelessWidget {
  const _Option({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final ThickDropdownItem<T> item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? p.chipSelected : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: item.key,
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  if (item.leading != null) ...[
                    item.leading!,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w400,
                        color: selected ? p.primaryDark : null,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_rounded, color: p.primary, size: 22),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
