import 'package:flutter/material.dart';

import '../../features/marker/domain/entities/marker_category.dart';
import '../theme/app_tokens.dart';
import '../theme/thick_shape.dart';
import 'category_icon.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 標記種類下拉選單（新增標記、編輯標記、編輯地點）
// ══════════════════════════════════════════════════════════════════════════════
//
// 主欄位：所選種類的圖示方塊＋名稱＋向下箭頭。
// 點一下在欄位正下方展開清單（不另開對話框），每項前有自己的圖示，
// 已選項淺青綠底、粗體、右側打勾；選完自動收起。
// 清單最高 280dp，超出時可捲動。

class CategoryDropdownField extends StatefulWidget {
  const CategoryDropdownField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.isEn,
    this.enabled = true,
  });

  final MarkerCategory value;
  final ValueChanged<MarkerCategory> onChanged;
  final bool isEn;
  final bool enabled;

  @override
  State<CategoryDropdownField> createState() => _CategoryDropdownFieldState();
}

class _CategoryDropdownFieldState extends State<CategoryDropdownField> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  void _pick(MarkerCategory c) {
    setState(() => _open = false);
    if (c != widget.value) widget.onChanged(c);
  }

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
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
            key: const Key('category-dropdown'),
            onTap: widget.enabled ? _toggle : null,
            child: SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 3),
                child: Row(
                  children: [
                    CategoryTile(widget.value, size: 34),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.value.localizedLabel(widget.isEn),
                        style: const TextStyle(fontSize: 15.5),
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
                  padding: const EdgeInsets.only(top: 8),
                  child: _OptionList(
                    value: widget.value,
                    isEn: widget.isEn,
                    onPick: _pick,
                  ),
                ),
        ),
      ],
    );
  }
}

class _OptionList extends StatelessWidget {
  const _OptionList({
    required this.value,
    required this.isEn,
    required this.onPick,
  });

  final MarkerCategory value;
  final bool isEn;
  final ValueChanged<MarkerCategory> onPick;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Container(
      key: const Key('category-options'),
      constraints: const BoxConstraints(maxHeight: 280),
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
          for (final c in MarkerCategory.values)
            _Option(
              category: c,
              selected: c == value,
              isEn: isEn,
              onTap: () => onPick(c),
            ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.category,
    required this.selected,
    required this.isEn,
    required this.onTap,
  });

  final MarkerCategory category;
  final bool selected;
  final bool isEn;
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
          key: Key('category-option-${category.name}'),
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  CategoryTile(category, size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      category.localizedLabel(isEn),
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
