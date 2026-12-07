import 'package:flutter/material.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/preferences_service.dart';

// ── v5 國家名稱整合摘要 Dialog ────────────────────────────────────────────────
//
// 資料庫升級到 v5 時（含還原舊版備份後的升級）若有改動資料，
// 摘要會寫入 SharedPreferences；首頁第一次開啟時顯示一次，按「知道了」後清除。

/// 摘要的明細文字（純函式，方便測試）
///
/// 格式：
///   「台灣」→ Taiwan：133 筆
///   …
///   旅程：N 筆已整合（有旅程變動時）
///
///   以下國家名稱無法辨識，已保持原樣：（有無法辨識的字串時）
///   Atlantis（1 筆）
String countryMigrationDetails(
    CountryMigrationSummary summary, AppLocalizations l10n) {
  String shown(String raw) =>
      raw.trim().isEmpty ? l10n.countryMigrationBlankName : raw;

  final lines = [
    for (final c in summary.markerChanges)
      l10n.countryMigrationLine(shown(c.from), c.to, c.count),
    if (summary.tripChangedCount > 0)
      l10n.countryMigrationTrips(summary.tripChangedCount),
  ];
  if (summary.unrecognized.isNotEmpty) {
    final unknown = summary.unrecognized.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    lines
      ..add('')
      ..add(l10n.countryMigrationUnrecognizedHeader)
      ..addAll([
        for (final e in unknown)
          l10n.countryMigrationUnrecognizedLine(shown(e.key), e.value),
      ]);
  }
  return lines.join('\n');
}

/// 有尚未顯示的摘要時顯示 Dialog；按「知道了」後清除，之後不再顯示。
/// 沒有摘要或摘要沒有任何改動時不顯示。回傳是否有顯示（啟動對話框佇列用）。
Future<bool> maybeShowCountryMigrationSummary(BuildContext context) async {
  final raw = await PreferencesService.instance.getCountryMigrationSummary();
  final summary = CountryMigrationSummary.tryParse(raw);
  if (summary == null || !summary.hasChanges) {
    if (raw != null) {
      // 格式錯誤或沒有改動的摘要直接清掉，避免每次都檢查
      await PreferencesService.instance.clearCountryMigrationSummary();
    }
    return false;
  }
  if (!context.mounted) return false;

  final l10n = AppLocalizations.of(context);
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.public, size: 40),
      title: Text(l10n.countryMigrationTitle(summary.markerChangedCount)),
      content: SingleChildScrollView(
        child: Text(countryMigrationDetails(summary, l10n)),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(l10n.gotIt),
        ),
      ],
    ),
  );
  await PreferencesService.instance.clearCountryMigrationSummary();
  return true;
}
