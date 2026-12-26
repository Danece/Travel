import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/services/trip_share_data.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../utils/trip_share_text.dart';
import 'trip_pdf_fonts.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripPdfBuilder：旅程分享 PDF（A4 直式）
// ══════════════════════════════════════════════════════════════════════════════
//
// 吃批次 1 的 TripShareData，不重算資料。分兩步：
//   1. buildTripPdfContent：把要畫的文字整理成純資料（TripPdfContent），
//      已套用模式 / 到達狀態 / 花費開關與缺字防護；測試直接檢查這份文字
//   2. TripPdfBuilder.build：把內容排成 A4 頁面（pdf 套件的 MultiPage 自動分頁）
//
// 版面（與批次 2 的圖片卡片一致）：
// - 封面：旅程名稱、日期區間・天數；回顧版加達成率
// - 依天分組：「Day N・日期」標題 + 停靠點（順序、名稱、國家）；
//   回顧版且開啟到達狀態時，右側顯示 已到達 / 略過 / 未到達
//   沒有安排的天顯示「（未安排）」
//   標題與第一個停靠點（或「（未安排）」）綁在同一塊（Inseparable），不會孤立在頁尾
// - 花費（只有 showExpenses 為 true 且資料含花費時）：總額與分類；
//   關閉時整區不存在，PDF 內不含任何金額（旅程預算、地點預算本來就不在分享資料中）
// - 頁尾：「旅途」與頁碼

/// 單一停靠點列
class TripPdfStopRow {
  const TripPdfStopRow({
    required this.order,
    required this.name,
    required this.country,
    required this.status,
    required this.statusLabel,
  });

  final int order;
  final String name;
  final String? country;

  /// 只有回顧版且開啟到達狀態時才有值
  final StopStatus? status;
  final String? statusLabel;
}

/// 一天
class TripPdfDay {
  const TripPdfDay({
    required this.title,
    required this.stops,
    required this.emptyLabel,
  });

  final String title;
  final List<TripPdfStopRow> stops;

  /// 沒有安排時的文字「（未安排）」；有停靠點時為 null
  final String? emptyLabel;
}

/// 花費分類列
class TripPdfExpenseRow {
  const TripPdfExpenseRow({
    required this.name,
    required this.amount,
    required this.percent,
    required this.ratio,
  });

  final String name;
  final String amount;
  final String percent;
  final double ratio;
}

/// 花費區
class TripPdfExpenses {
  const TripPdfExpenses({
    required this.title,
    required this.total,
    required this.rows,
    required this.emptyLabel,
  });

  final String title;

  /// 「總花費 ¥2,000」
  final String total;
  final List<TripPdfExpenseRow> rows;

  /// 沒有花費紀錄時的文字；有分類時為 null
  final String? emptyLabel;
}

/// PDF 要畫的全部內容（純文字資料）
class TripPdfContent {
  const TripPdfContent({
    required this.title,
    required this.subtitle,
    required this.completion,
    required this.days,
    required this.expenses,
    required this.brand,
    required this.missingChars,
  });

  final String title;
  final String subtitle;

  /// 回顧版的達成率文字；規劃版為 null
  final String? completion;
  final List<TripPdfDay> days;

  /// 花費區；開關關閉或資料沒有花費時為 null
  final TripPdfExpenses? expenses;
  final String brand;

  /// 字型沒有、已被移除的字元（供 log 與測試）
  final String missingChars;

  /// 所有會畫進 PDF 的文字（不含頁碼）
  List<String> get allText => [
        title,
        subtitle,
        if (completion != null) completion!,
        for (final d in days) ...[
          d.title,
          if (d.emptyLabel != null) d.emptyLabel!,
          for (final s in d.stops) ...[
            '${s.order}',
            s.name,
            if (s.country != null) s.country!,
            if (s.statusLabel != null) s.statusLabel!,
          ],
        ],
        if (expenses != null) ...[
          expenses!.title,
          expenses!.total,
          if (expenses!.emptyLabel != null) expenses!.emptyLabel!,
          for (final r in expenses!.rows) ...[r.name, r.amount, r.percent],
        ],
        brand,
      ];
}

/// 把分享資料整理成 PDF 內容。
///
/// [fonts] 不為 null 時套用缺字防護：移除字型沒有的字元並寫 log；
/// 名稱整個被移除時改顯示「?」，避免空白一行。
TripPdfContent buildTripPdfContent(
  TripShareData data,
  AppLocalizations l10n, {
  required TripShareMode mode,
  required bool showArrival,
  required bool showExpenses,
  TripPdfFonts? fonts,
}) {
  final missing = StringBuffer();
  String clean(String s) {
    if (fonts == null) return s;
    final out = fonts.sanitize(s, onMissing: missing.write);
    return out.trim().isEmpty && s.trim().isNotEmpty ? '?' : out;
  }

  final recap = mode == TripShareMode.recap;
  final drawStatus = recap && showArrival;
  final dayFormat = DateFormat('M/d');
  final c = data.completion;

  final days = [
    for (final d in data.days)
      TripPdfDay(
        title: [
          l10n.tripDayTab(d.dayIndex + 1),
          if (d.date != null) dayFormat.format(d.date!),
        ].join('・'),
        emptyLabel: d.stops.isEmpty ? l10n.shareDayEmpty : null,
        stops: [
          for (final s in d.stops)
            TripPdfStopRow(
              order: s.order,
              name: clean(s.name),
              country: s.countryLabel == null ? null : clean(s.countryLabel!),
              status: drawStatus ? s.status : null,
              statusLabel: drawStatus ? l10n.shareCardStatus(s.status) : null,
            ),
        ],
      ),
  ];

  // 花費：開關開啟且資料含花費才產生（開關關閉時 builder 根本不讀花費）
  final e = data.expenses;
  final expenses = showExpenses && e != null
      ? TripPdfExpenses(
          title: l10n.shareCardExpenses,
          total:
              '${l10n.shareExpenseTotal} ${formatTripMoney(e.total, e.currency)}',
          emptyLabel: e.categories.isEmpty ? l10n.shareNoExpenses : null,
          rows: [
            for (final cat in e.categories)
              TripPdfExpenseRow(
                name: l10n.expenseCategoryName(cat.category),
                amount: formatTripMoney(cat.amount, e.currency),
                percent: '${cat.percent}%',
                ratio: cat.ratio,
              ),
          ],
        )
      : null;

  final content = TripPdfContent(
    title: clean(data.tripName),
    subtitle: [
      formatTripRange(data.startDate, data.endDate, l10n),
      if (data.dayCount > 0) l10n.shareDayCount(data.dayCount),
    ].join('・'),
    completion: !recap
        ? null
        : c.percent == null
            ? l10n.shareCompletionNone
            : l10n.shareCardCompletion(c.arrived, c.denominator, c.percent!),
    days: days,
    expenses: expenses,
    brand: '旅途',
    missingChars: missing.toString(),
  );

  if (content.missingChars.isNotEmpty) {
    // 缺字不讓產出失敗：已移除，只記錄 log（不記錄完整名稱，只列缺的字）
    debugPrint('旅程 PDF：字型缺字已略過 '
        '${content.missingChars.runes.map((r) => 'U+${r.toRadixString(16).toUpperCase()}').toSet().join(' ')}');
  }
  return content;
}

/// 產生 PDF 的結果
class TripPdfResult {
  const TripPdfResult(this.bytes, this.pageCount);

  final Uint8List bytes;
  final int pageCount;
}

class TripPdfBuilder {
  TripPdfBuilder(this.fonts);

  final TripPdfFonts fonts;

  // ── 寫死的配色（1.9.0 設計 token，與分享圖片一致）──────────────────────
  static const _brand = PdfColor.fromInt(0xFF006B5E);
  static const _headerLight = PdfColor.fromInt(0xFF0B8A7A);
  static const _brandDark = PdfColor.fromInt(0xFF00473F);
  static const _ink = PdfColor.fromInt(0xFF1C2B27);
  static const _muted = PdfColor.fromInt(0xFF5A6A65);
  static const _line = PdfColor.fromInt(0xFFD5E3DE);
  static const _expenseBg = PdfColor.fromInt(0xFFE3F1ED);
  static const _chart = PdfColor.fromInt(0xFF3D6F8F);
  static const _arrived = PdfColor.fromInt(0xFF2E7D32);
  static const _skipped = PdfColor.fromInt(0xFFC62828);
  static const _pending = PdfColor.fromInt(0xFFEF6C00);

  /// 「旅途」印章標誌：底色方塊＋內側框線＋直排「旅」「途」
  pw.Widget _logo(double size, {required PdfColor bg, required PdfColor ink}) {
    final glyph = pw.TextStyle(
        color: ink,
        fontSize: size * 0.30,
        lineSpacing: 0,
        fontWeight: pw.FontWeight.bold);
    return pw.Container(
      width: size,
      height: size,
      padding: pw.EdgeInsets.all(size * 0.09),
      decoration: pw.BoxDecoration(
        color: bg,
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(size * 0.08)),
      ),
      child: pw.Container(
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: ink, width: size * 0.035),
        ),
        alignment: pw.Alignment.center,
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [pw.Text('旅', style: glyph), pw.Text('途', style: glyph)],
        ),
      ),
    );
  }

  /// A4 直式；邊界 36pt（約 1.27 cm）
  static final pageFormat = PdfPageFormat.a4.copyWith(
    marginLeft: 36,
    marginRight: 36,
    marginTop: 36,
    marginBottom: 30,
  );

  /// 產生 PDF。[compress] 為 false 時內容不壓縮（測試檢查文字用）。
  Future<TripPdfResult> build(
    TripShareData data,
    AppLocalizations l10n, {
    required TripShareMode mode,
    required bool showArrival,
    required bool showExpenses,
    bool compress = true,
  }) async {
    final content = buildTripPdfContent(data, l10n,
        mode: mode,
        showArrival: showArrival,
        showExpenses: showExpenses,
        fonts: fonts);

    final doc = pw.Document(
      compress: compress,
      title: content.title,
      creator: content.brand,
      theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
    );
    doc.addPage(pw.MultiPage(
      pageFormat: pageFormat,
      // 預設最多 20 頁；長行程放寬（每頁約 20 個停靠點）
      maxPages: 500,
      footer: (ctx) => _footer(content, ctx),
      build: (_) => tripPdfBody(content),
    ));
    final bytes = await doc.save();
    return TripPdfResult(bytes, doc.document.pdfPageList.pages.length);
  }

  // ── 版面 ────────────────────────────────────────────────────────────────

  /// 內文（依序排入頁面；MultiPage 依高度自動分頁）
  List<pw.Widget> tripPdfBody(TripPdfContent content) => [
        _cover(content),
        for (final day in content.days) ...[
          // 標題 + 第一個停靠點（或「（未安排）」）綁在一起，不讓標題孤立在頁尾
          pw.Inseparable(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                _dayTitle(day.title),
                if (day.emptyLabel != null)
                  _emptyDay(day.emptyLabel!)
                else
                  _stop(day.stops.first),
              ],
            ),
          ),
          for (final s in day.stops.skip(1)) _stop(s),
        ],
        if (content.expenses != null)
          pw.Inseparable(child: _expenses(content.expenses!)),
      ];

  pw.Widget _cover(TripPdfContent c) => pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(22, 22, 22, 20),
        margin: const pw.EdgeInsets.only(bottom: 8),
        decoration: const pw.BoxDecoration(
          gradient: pw.LinearGradient(
            begin: pw.Alignment.topLeft,
            end: pw.Alignment.bottomRight,
            colors: [_headerLight, _brandDark],
          ),
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(12)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Text(c.title,
                      style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold)),
                ),
                pw.SizedBox(width: 10),
                _logo(40, bg: PdfColors.white, ink: _brand),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Text(c.subtitle,
                style: const pw.TextStyle(
                    color: PdfColor.fromInt(0xDDFFFFFF), fontSize: 11)),
            if (c.completion != null) ...[
              pw.SizedBox(height: 10),
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: const pw.BoxDecoration(
                  color: PdfColor.fromInt(0x33FFFFFF),
                  borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
                ),
                child: pw.Text(c.completion!,
                    style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold)),
              ),
            ],
          ],
        ),
      );

  pw.Widget _dayTitle(String title) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 14, bottom: 2),
        padding: const pw.EdgeInsets.only(bottom: 4),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: _brand, width: 1)),
        ),
        child: pw.Text(title,
            style: pw.TextStyle(
                color: _brand, fontSize: 13, fontWeight: pw.FontWeight.bold)),
      );

  pw.Widget _emptyDay(String label) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        child: pw.Text(label,
            style: const pw.TextStyle(color: _muted, fontSize: 10)),
      );

  pw.Widget _stop(TripPdfStopRow s) {
    final skipped = s.status == StopStatus.skipped;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.6)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          // 順序圓點
          pw.Container(
            width: 18,
            height: 18,
            alignment: pw.Alignment.center,
            decoration: const pw.BoxDecoration(
                color: _brand, shape: pw.BoxShape.circle),
            child: pw.Text('${s.order}',
                style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold)),
          ),
          pw.SizedBox(width: 10),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(s.name,
                    style: pw.TextStyle(
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                        color: skipped ? _skipped : _ink)),
                if (s.country != null)
                  pw.Text(s.country!,
                      style: const pw.TextStyle(color: _muted, fontSize: 9)),
              ],
            ),
          ),
          if (s.statusLabel != null) ...[
            pw.SizedBox(width: 8),
            _statusChip(s.status!, s.statusLabel!),
          ],
        ],
      ),
    );
  }

  pw.Widget _statusChip(StopStatus status, String label) {
    final color = switch (status) {
      StopStatus.arrived => _arrived,
      StopStatus.skipped => _skipped,
      StopStatus.pending => _pending,
    };
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: color, width: 0.8),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
      ),
      child: pw.Text(label,
          style: pw.TextStyle(
              color: color, fontSize: 8, fontWeight: pw.FontWeight.bold)),
    );
  }

  pw.Widget _expenses(TripPdfExpenses e) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 18),
        padding: const pw.EdgeInsets.all(14),
        decoration: const pw.BoxDecoration(
          color: _expenseBg,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              children: [
                pw.Text(e.title,
                    style: pw.TextStyle(
                        color: _brand,
                        fontSize: 13,
                        fontWeight: pw.FontWeight.bold)),
                pw.Spacer(),
                pw.Text(e.total,
                    style: pw.TextStyle(
                        fontSize: 12, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            if (e.emptyLabel != null)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 6),
                child: pw.Text(e.emptyLabel!,
                    style: const pw.TextStyle(color: _muted, fontSize: 10)),
              ),
            for (final r in e.rows)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 8),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Row(
                      children: [
                        pw.Expanded(
                            child: pw.Text(r.name,
                                style: const pw.TextStyle(fontSize: 10))),
                        pw.Text('${r.amount}（${r.percent}）',
                            style: const pw.TextStyle(
                                fontSize: 10, color: _muted)),
                      ],
                    ),
                    pw.SizedBox(height: 3),
                    // 占比長條（兩段 flex：已占比例 / 剩餘）
                    _ratioBar(r.ratio),
                  ],
                ),
              ),
          ],
        ),
      );

  /// 占比長條：以千分比分配 flex，避免 0 或 1 時出現 flex 為 0
  pw.Widget _ratioBar(double ratio) {
    final filled = (ratio.clamp(0.0, 1.0) * 1000).round();
    pw.Widget seg(int flex, PdfColor color) => pw.Expanded(
          flex: flex,
          child: pw.Container(height: 4, color: color),
        );
    return pw.ClipRRect(
      horizontalRadius: 2,
      verticalRadius: 2,
      child: pw.Row(children: [
        if (filled > 0) seg(filled, _chart),
        if (filled < 1000) seg(1000 - filled, _line),
      ]),
    );
  }

  pw.Widget _footer(TripPdfContent c, pw.Context ctx) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 10),
        child: pw.Row(
          children: [
            pw.Text(c.brand,
                style: pw.TextStyle(
                    color: _brand, fontSize: 8, fontWeight: pw.FontWeight.bold)),
            pw.Spacer(),
            pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}',
                style: const pw.TextStyle(color: _muted, fontSize: 8)),
          ],
        ),
      );
}
