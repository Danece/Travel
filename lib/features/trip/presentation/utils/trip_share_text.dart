import 'package:intl/intl.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/services/trip_share_data.dart';
import '../trip_l10n.dart';
import 'trip_format.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 旅程分享：文字版面（純函式）
// ══════════════════════════════════════════════════════════════════════════════
//
// 預覽頁與「分享」按鈕共用同一份行清單：預覽依行的種類套樣式，
// 分享時把文字串起來，兩者內容一定一致。圖片版面於下一批另做。

enum TripShareMode {
  plan, // 行程規劃版：各天要去哪裡
  recap, // 旅後回顧版：另附達成率
}

enum TripShareLineKind { title, subtitle, summary, day, stop, empty, section, item }

class TripShareLine {
  const TripShareLine(this.kind, this.text, {this.status});

  final TripShareLineKind kind;
  final String text;

  /// 停靠點的到達狀態（僅 stop 且開啟「顯示到達狀態」時有值，預覽用來顯示圖示）
  final StopStatus? status;
}

/// 到達狀態符號（分享純文字用）
String _statusMark(StopStatus s) => switch (s) {
      StopStatus.arrived => '✓',
      StopStatus.skipped => '✗',
      StopStatus.pending => '○',
    };

List<TripShareLine> buildTripShareLines(
  TripShareData data,
  AppLocalizations l10n, {
  required TripShareMode mode,
  required bool showArrival,
  required bool showExpenses,
}) {
  final dayFormat = DateFormat('M/d');
  final lines = <TripShareLine>[
    TripShareLine(TripShareLineKind.title, data.tripName),
    TripShareLine(
      TripShareLineKind.subtitle,
      [
        formatTripRange(data.startDate, data.endDate, l10n),
        if (data.dayCount > 0) l10n.shareDayCount(data.dayCount),
      ].join('・'),
    ),
  ];

  // 旅後回顧版：達成率（分母為 0 時改用文案，不顯示 NaN）
  if (mode == TripShareMode.recap) {
    final c = data.completion;
    lines.add(TripShareLine(
      TripShareLineKind.summary,
      c.percent == null
          ? l10n.shareCompletionNone
          : l10n.shareCompletion(c.percent!, c.arrived, c.denominator),
    ));
  }

  for (final day in data.days) {
    lines.add(TripShareLine(
      TripShareLineKind.day,
      [
        l10n.tripDayTab(day.dayIndex + 1),
        if (day.date != null) dayFormat.format(day.date!),
      ].join('・'),
    ));
    if (day.stops.isEmpty) {
      lines.add(TripShareLine(TripShareLineKind.empty, l10n.shareDayEmpty));
    }
    for (final s in day.stops) {
      final country = s.countryLabel == null ? '' : '（${s.countryLabel}）';
      final mark = showArrival ? ' ${_statusMark(s.status)}' : '';
      lines.add(TripShareLine(
        TripShareLineKind.stop,
        '${s.order}. ${s.name}$country$mark',
        status: showArrival ? s.status : null,
      ));
    }
  }

  // 花費：開關開啟且資料有花費時才加入
  final expenses = data.expenses;
  if (showExpenses && expenses != null) {
    lines.add(TripShareLine(
      TripShareLineKind.section,
      '${l10n.shareExpenseTotal} ${formatTripMoney(expenses.total, expenses.currency)}',
    ));
    if (expenses.categories.isEmpty) {
      lines.add(TripShareLine(TripShareLineKind.empty, l10n.shareNoExpenses));
    }
    for (final c in expenses.categories) {
      lines.add(TripShareLine(
        TripShareLineKind.item,
        '${l10n.expenseCategoryName(c.category)} '
        '${formatTripMoney(c.amount, expenses.currency)}（${c.percent}%）',
      ));
    }
  }
  return lines;
}

/// 分享用的純文字（每行一段，天與天之間空一行）
String tripShareText(List<TripShareLine> lines) {
  final buffer = StringBuffer();
  for (final (i, line) in lines.indexed) {
    final blankBefore = i > 0 &&
        (line.kind == TripShareLineKind.day ||
            line.kind == TripShareLineKind.section);
    if (blankBefore) buffer.writeln();
    buffer.writeln(line.text);
  }
  return buffer.toString().trimRight();
}
