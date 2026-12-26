import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/utils/country_normalizer.dart';
import '../../../../core/utils/photo_path_resolver.dart';
import '../../../../core/widgets/category_icon.dart';
import '../../../../core/widgets/rating_stamps.dart';
import '../../../../core/widgets/thick/thick.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../../marker/presentation/widgets/share_bottom_sheet.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 地圖總覽：選取標記後由下方滑入的資訊面板
// ══════════════════════════════════════════════════════════════════════════════
//
// 標記名稱、「日本・文化・日期」、印章評分、心得預覽（最多 2 行）、
// 主按鈕「查看詳情」＋分享次按鈕。有照片時左側顯示縮圖，沒有則顯示種類圖示。
// 不擋地圖互動（由地圖頁以 IgnorePointer／AnimatedSlide 控制顯示）。

class MarkerInfoPanel extends StatelessWidget {
  const MarkerInfoPanel({
    super.key,
    required this.entity,
    required this.onNavigate,
    required this.onClose,
  });

  final MarkerEntity entity;
  final VoidCallback onNavigate;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final p = TmPalette.of(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final category = MarkerCategory.fromString(entity.category);
    final d = entity.createdAt;
    final date = '${d.year}/${d.month.toString().padLeft(2, '0')}/'
        '${d.day.toString().padLeft(2, '0')}';
    final meta = [
      CountryNormalizer.displayName(entity.country, isEn: l10n.isEn),
      category.localizedLabel(l10n.isEn),
      date,
    ].join(l10n.isEn ? ' · ' : '・');

    return Container(
      key: const Key('marker-info-panel'),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(TmRadius.sheet)),
        border: Border(top: BorderSide(color: p.border, width: 1.5)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x33002822), blurRadius: 18, offset: Offset(0, -4)),
        ],
      ),
      padding: EdgeInsets.fromLTRB(18, 8, 10, 14 + bottomPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 把手
          Center(
            child: Container(
              width: 40,
              height: 5,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: p.borderStrong,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Leading(entity: entity, category: category),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: p.muted),
                    ),
                    const SizedBox(height: 7),
                    RatingStamps(rating: entity.rating, size: 17),
                  ],
                ),
              ),
              IconButton(
                key: const Key('marker-info-close'),
                icon: Icon(Icons.close_rounded, color: p.muted),
                onPressed: onClose,
                tooltip: l10n.cancel,
              ),
            ],
          ),
          if (entity.note.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                entity.note.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: p.muted, height: 1.4),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                Expanded(
                  child: ThickButton(
                    key: const Key('marker-info-detail'),
                    onPressed: onNavigate,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.article_outlined, size: 20),
                        const SizedBox(width: 8),
                        Text(l10n.mapViewDetail),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ThickButton(
                  key: const Key('marker-info-share'),
                  variant: ThickButtonVariant.secondary,
                  tooltip: l10n.actionShare,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onPressed: () => showShareBottomSheet(context, entity),
                  child: const Icon(Icons.ios_share_rounded, size: 21),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 左側：有照片顯示縮圖，否則顯示種類圖示方塊
class _Leading extends StatelessWidget {
  const _Leading({required this.entity, required this.category});

  final MarkerEntity entity;
  final MarkerCategory category;

  @override
  Widget build(BuildContext context) {
    final raw = entity.photoPaths.isNotEmpty ? entity.photoPaths.first : null;
    final path = raw == null ? null : PhotoPathResolver.resolve(raw);
    if (path == null || !File(path).existsSync()) {
      return CategoryTile(category, size: 58);
    }
    final p = TmPalette.of(context);
    return Container(
      width: 58,
      height: 58,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(TmRadius.tile),
        border: Border.all(color: p.border, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: 180,
        errorBuilder: (_, __, ___) => CategoryTile(category, size: 58),
      ),
    );
  }
}
