import 'package:flutter/material.dart';

import 'app_loading.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 頁面骨架：資料載入前顯示，版面與載入後一致
// ══════════════════════════════════════════════════════════════════════════════

/// 首頁骨架：標題列、快速入口、統計概覽、最近新增
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('home-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      children: [
        // 標題列：Logo + 名稱 + 副標
        const SkeletonShimmer(
          child: Row(
            children: [
              SkeletonBox(width: 60, height: 60, radius: 12),
              SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 120, height: 22, radius: 6),
                  SizedBox(height: 8),
                  SkeletonBox(width: 160, height: 12, radius: 4),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        const SkeletonShimmer(child: SkeletonBox(width: 72, height: 16)),
        const SizedBox(height: 12),
        // 快速入口：三顆 + 一顆寬的
        SkeletonShimmer(
          child: Column(
            children: [
              Row(
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    const Expanded(child: SkeletonBox(height: 88, radius: 16)),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              const SkeletonBox(width: double.infinity, height: 88, radius: 16),
            ],
          ),
        ),
        const SizedBox(height: 28),
        const SkeletonShimmer(child: SkeletonBox(width: 72, height: 16)),
        const SizedBox(height: 12),
        // 統計概覽：主卡 + 兩張小卡
        const SkeletonShimmer(
          child: Column(
            children: [
              SkeletonBox(width: double.infinity, height: 190, radius: 18),
              SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: SkeletonBox(height: 140, radius: 18)),
                  SizedBox(width: 12),
                  Expanded(child: SkeletonBox(height: 140, radius: 18)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        const SkeletonShimmer(child: SkeletonBox(width: 72, height: 16)),
        const SizedBox(height: 12),
        const SkeletonShimmer(
          child: SkeletonBox(width: double.infinity, height: 190, radius: 18),
        ),
      ],
    );
  }
}

/// 時間軸骨架：左側時間線 + 標記卡片
class TimelineSkeleton extends StatelessWidget {
  const TimelineSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const Key('timeline-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
      children: [
        const SkeletonShimmer(
          child: Row(
            children: [
              SkeletonBox(width: 64, height: 34, radius: 17),
              SizedBox(width: 10),
              SkeletonBox(width: 64, height: 34, radius: 17),
            ],
          ),
        ),
        const SizedBox(height: 28),
        for (var i = 0; i < 4; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SkeletonShimmer(
                    child: SkeletonBox(width: 12, height: 12, radius: 6)),
                SizedBox(width: 26),
                Expanded(
                  child: SkeletonCard(
                    padding: EdgeInsets.all(10),
                    child: Row(
                      children: [
                        SkeletonBox(width: 60, height: 60, radius: 12),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SkeletonBox(width: 120, height: 14, radius: 4),
                              SizedBox(height: 8),
                              SkeletonBox(width: 70, height: 12, radius: 4),
                              SizedBox(height: 8),
                              SkeletonBox(width: 90, height: 12, radius: 4),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
