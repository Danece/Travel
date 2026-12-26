import 'package:flutter/material.dart';

import '../../features/marker/domain/entities/marker_category.dart';
import 'category_icon.dart';
import 'thick_dropdown_field.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 標記種類下拉選單（新增標記、編輯標記、編輯地點）
// ══════════════════════════════════════════════════════════════════════════════
//
// 外觀與行為由共用的 ThickDropdownField 提供：
// 主欄位＝所選種類的圖示方塊＋名稱＋向下箭頭；點一下在欄位正下方展開清單，
// 每項前有自己的圖示，已選項淺青綠底、粗體、右側打勾；選完自動收起。

class CategoryDropdownField extends StatelessWidget {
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
  Widget build(BuildContext context) => ThickDropdownField<MarkerCategory>(
        fieldKey: const Key('category-dropdown'),
        optionsKey: const Key('category-options'),
        value: value,
        enabled: enabled,
        onChanged: onChanged,
        items: [
          for (final c in MarkerCategory.values)
            ThickDropdownItem(
              key: Key('category-option-${c.name}'),
              value: c,
              label: c.localizedLabel(isEn),
              leading: CategoryTile(c, size: 34),
            ),
        ],
      );
}
