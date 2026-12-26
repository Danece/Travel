import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/loading/app_loading.dart';
import '../../../../core/widgets/thick/thick.dart';

// ── 地圖載入標記卡片 ──────────────────────────────────────────────────────────
//
// 地圖頁頂部浮出：左側轉圈、「正在載入標記…」、右側「已載入／總數」，下方進度條。
// 總數未知（還在讀資料庫）時不顯示數字，進度條為 0。
// 尚未載入位置的灰色剪影在階段 D 的疊加標記層實作。

class MapLoadingCard extends StatelessWidget {
  const MapLoadingCard({super.key, required this.loaded, required this.total});

  final int loaded;

  /// 0 表示總數尚未得知
  final int total;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = TmPalette.of(context);
    return ThickCard(
      key: const Key('map-loading-card'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const AppSpinner(size: 24, strokeWidth: 3.5),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.mapLoadingMarkers,
                  style: const TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
              ),
              if (total > 0)
                Text(
                  '$loaded / $total',
                  key: const Key('map-loading-count'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: p.primaryDark,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ThickProgressBar(
            value: total > 0 ? loaded / total : 0,
            height: 10,
          ),
        ],
      ),
    );
  }
}
