import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/theme/thick_shape.dart';
import '../../../../core/widgets/stamp_logo_mark.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/services/trip_share_data.dart';
import '../../domain/services/trip_share_paging.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../utils/trip_share_text.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripShareCardWidget：旅程分享圖片的單張卡片
// ══════════════════════════════════════════════════════════════════════════════
//
// 沿用標記分享卡（ShareCardWidget）的做法：
// - 寬度固定 360dp、高度依內容
// - 顏色全部寫死，不讀 Theme，截圖結果不受深色模式影響
// - 文字語系由外部傳入 [l10n]：卡片會在畫面外另外渲染成 PNG，
//   那裡沒有 Localizations / Theme 可讀
//
// 版面（由上而下）：
//   1. 封面（僅第一張）：旅程名稱、日期區間・天數；回顧版加達成率
//      其餘張：細條標題（旅程名稱），讓單張圖片也看得出是哪趟旅程
//   2. 停靠點：依天分組「Day N・日期」，跨張時標「（續）」；
//      回顧版且開啟到達狀態時，右側顯示 已到達 / 略過 / 未到達
//   3. 花費（僅最後一張，且 showExpenses 為 true、資料含花費時）：
//      總額與分類；關閉時整區不存在
//   4. 底部：小印章＋「旅途」（多張時附頁碼）

class TripShareCardWidget extends StatelessWidget {
  const TripShareCardWidget({
    super.key,
    required this.data,
    required this.page,
    required this.l10n,
    required this.mode,
    required this.showArrival,
    required this.showExpenses,
  });

  final TripShareData data;
  final TripShareCardPage page;
  final AppLocalizations l10n;
  final TripShareMode mode;
  final bool showArrival;
  final bool showExpenses;

  static const double cardWidth = 360;

  // ── 寫死的配色（1.9.0 設計 token；不讀 Theme）──────────────────────────
  static const _brand = TmColors.primary;
  static const _headerLight = Color(0xFF0B8A7A); // 與首頁深色卡相同的漸層
  static const _headerDark = TmColors.primaryDark;
  static const _ink = Color(0xFF1C2B27);
  static const _muted = TmColors.muted;
  static const _line = TmColors.border;
  static const _paper = TmColors.background;
  static const _arrived = Color(0xFF2E7D32);
  static const _skipped = Color(0xFFC62828); // 略過＝紅
  static const _pending = Color(0xFFEF6C00);

  /// 回顧版且開啟到達狀態時才畫狀態
  bool get _drawStatus => mode == TripShareMode.recap && showArrival;

  /// 花費區：最後一張、開關開啟、且資料含花費
  bool get _drawExpenses =>
      page.isLast && showExpenses && data.expenses != null;

  @override
  Widget build(BuildContext context) {
    // 固定字級縮放與預設字型樣式：畫面上與畫面外渲染的尺寸一致
    return MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.noScaling),
      child: DefaultTextStyle(
        style: const TextStyle(
            fontSize: 14,
            color: _ink,
            height: 1.3,
            decoration: TextDecoration.none),
        child: SizedBox(
          width: cardWidth,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: const ShapeDecoration(
              color: _paper,
              shape: ThickShape(
                side: BorderSide(color: _line, width: TmThickness.side),
                radius: 20,
                bottomWidth: 5,
                bottomColor: TmColors.borderStrong,
              ),
            ),
            child: ColoredBox(
              color: _paper,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  page.isFirst ? _cover() : _slimHeader(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [for (final d in page.days) _day(d)],
                    ),
                  ),
                  if (_drawExpenses) _expenses(data.expenses!),
                  _footer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── 1. 封面 ────────────────────────────────────────────────────────────
  Widget _cover() {
    final c = data.completion;
    final subtitle = [
      formatTripRange(data.startDate, data.endDate, l10n),
      if (data.dayCount > 0) l10n.shareDayCount(data.dayCount),
    ].join('・');

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_headerLight, _headerDark],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  data.tripName,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 12),
              // 白底印章：在深色標題區上清楚可見
              const StampLogoMark(
                  size: 44, color: Colors.white, inkColor: _brand),
            ],
          ),
          const SizedBox(height: 6),
          Text(subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
          // 回顧版：達成率（分母為 0 時用文案，不顯示 NaN）
          if (mode == TripShareMode.recap) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('share-card-completion'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.flag_rounded, color: Colors.white, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    c.percent == null
                        ? l10n.shareCompletionNone
                        : l10n.shareCardCompletion(
                            c.arrived, c.denominator, c.percent!),
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 非第一張的細條標題：只放旅程名稱
  Widget _slimHeader() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [_headerLight, _headerDark]),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Text(
          data.tripName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
        ),
      );

  // ── 2. 停靠點 ──────────────────────────────────────────────────────────
  Widget _day(TripShareCardDay d) {
    final title = [
      l10n.tripDayTab(d.day.dayIndex + 1),
      if (d.day.date != null) DateFormat('M/d').format(d.day.date!),
    ].join('・');

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            d.continued ? '$title${l10n.shareCardContinued}' : title,
            style: const TextStyle(
                color: _brand, fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          if (d.stops.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(l10n.shareDayEmpty,
                  style: const TextStyle(color: _muted, fontSize: 13)),
            ),
          for (final s in d.stops) _stop(s),
        ],
      ),
    );
  }

  Widget _stop(TripShareStop s) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _line, width: 0.8)),
      ),
      child: Row(
        children: [
          _leadingDot(s),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _drawStatus && s.status == StopStatus.skipped
                        ? _skipped
                        : _ink,
                  ),
                ),
                if (s.countryLabel != null)
                  Text(s.countryLabel!,
                      style: const TextStyle(color: _muted, fontSize: 12)),
              ],
            ),
          ),
          if (_drawStatus) ...[
            const SizedBox(width: 8),
            _statusChip(s.status),
          ],
        ],
      ),
    );
  }

  /// 列首圓點：已到達＝勾圈、略過＝空圈（僅在畫狀態時），其餘為順序數字
  Widget _leadingDot(TripShareStop s) {
    if (_drawStatus && s.status == StopStatus.arrived) {
      return Container(
        width: 22,
        height: 22,
        decoration:
            const BoxDecoration(color: _arrived, shape: BoxShape.circle),
        child: const Icon(Icons.check_rounded, color: Colors.white, size: 15),
      );
    }
    if (_drawStatus && s.status == StopStatus.skipped) {
      return Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: _skipped, width: 2),
        ),
      );
    }
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: _brand, shape: BoxShape.circle),
      child: Text('${s.order}',
          style: const TextStyle(
              color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }

  Widget _statusChip(StopStatus status) {
    final color = switch (status) {
      StopStatus.arrived => _arrived,
      StopStatus.skipped => _skipped,
      StopStatus.pending => _pending,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(TmRadius.chip),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        l10n.shareCardStatus(status),
        style:
            TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }

  // ── 3. 花費 ────────────────────────────────────────────────────────────
  Widget _expenses(TripShareExpenses e) {
    return Container(
      key: const ValueKey('share-card-expenses'),
      margin: const EdgeInsets.fromLTRB(18, 14, 18, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: TmColors.tileBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: TmColors.tileBorder, width: TmThickness.side),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(l10n.shareCardExpenses,
                  style: const TextStyle(
                      color: _brand,
                      fontSize: 14,
                      fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(
                '${l10n.shareExpenseTotal} ${formatTripMoney(e.total, e.currency)}',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (e.categories.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(l10n.shareNoExpenses,
                  style: const TextStyle(color: _muted, fontSize: 13)),
            ),
          for (final c in e.categories)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(l10n.expenseCategoryName(c.category),
                            style: const TextStyle(fontSize: 13)),
                      ),
                      Text(
                        '${formatTripMoney(c.amount, e.currency)}（${c.percent}%）',
                        style: const TextStyle(fontSize: 13, color: _muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  // 占比長條
                  _ChartBar(ratio: c.ratio),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── 4. 底部 ────────────────────────────────────────────────────────────
  Widget _footer() => Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
        child: Row(
          children: [
            const StampLogoMark(size: 16),
            const SizedBox(width: 6),
            const Text('旅途',
                style: TextStyle(
                    color: _brand, fontSize: 11, fontWeight: FontWeight.w800)),
            const SizedBox(width: 5),
            const Text('TRAVELMARK',
                style: TextStyle(
                    color: _muted,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2)),
            const Spacer(),
            if (page.total > 1)
              Text(l10n.shareCardPage(page.index + 1, page.total),
                  style: const TextStyle(color: _muted, fontSize: 10)),
          ],
        ),
      );
}

/// 花費占比長條：淺色軌道＋藍色漸層（與旅程總結的圖表長條相同）
class _ChartBar extends StatelessWidget {
  const _ChartBar({required this.ratio});
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final r = ratio.isFinite ? ratio.clamp(0.0, 1.0).toDouble() : 0.0;
    return Container(
      height: 7,
      decoration: BoxDecoration(
        color: TmColors.track,
        borderRadius: BorderRadius.circular(4),
      ),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: r,
        heightFactor: 1,
        child: r <= 0
            ? null
            : Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [TmColors.chartBright, TmColors.chartDeep]),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
      ),
    );
  }
}
