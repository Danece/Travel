import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

// ══════════════════════════════════════════════════════════════════════════════
// 旅程分享 PDF：中文字型（Noto Sans TC Regular / Bold，OFL 授權）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 字型檔放在 assets/fonts/，授權全文 OFL.txt 同資料夾（main.dart 註冊到授權頁）
// - 只在第一次產生 PDF 時才從 asset 載入，之後沿用快取：不影響 App 啟動速度
// - 缺字防護：載入時記下字型涵蓋的字元，產生 PDF 前把字型沒有的字移除並寫 log，
//   避免 PDF 出現方框（.notdef），也不讓產出失敗

class TripPdfFonts {
  TripPdfFonts({
    required this.regular,
    required this.bold,
    required Set<int> coverage,
  }) : _coverage = coverage;

  /// 由字型位元組建立（測試可直接讀檔傳入）
  factory TripPdfFonts.fromBytes(ByteData regular, ByteData bold) {
    // 字型涵蓋的字元：Regular / Bold 為同一套字集，兩者交集較保險
    final r = TtfParser(regular).charToGlyphIndexMap.keys.toSet();
    final b = TtfParser(bold).charToGlyphIndexMap.keys.toSet();
    return TripPdfFonts(
      regular: pw.Font.ttf(regular),
      bold: pw.Font.ttf(bold),
      coverage: r.intersection(b),
    );
  }

  static const regularAsset = 'assets/fonts/NotoSansTC-Regular.ttf';
  static const boldAsset = 'assets/fonts/NotoSansTC-Bold.ttf';

  final pw.Font regular;
  final pw.Font bold;
  final Set<int> _coverage;

  static Future<TripPdfFonts>? _cached;

  /// 從 asset 載入（只載入一次，之後回傳同一份）；失敗時清掉快取以便重試
  static Future<TripPdfFonts> load([AssetBundle? bundle]) {
    return _cached ??= () async {
      final b = bundle ?? rootBundle;
      final regular = await b.load(regularAsset);
      final bold = await b.load(boldAsset);
      return TripPdfFonts.fromBytes(regular, bold);
    }()
        .catchError((Object e) {
      _cached = null;
      throw e;
    });
  }

  /// 字型是否有此字元
  bool covers(int rune) => _coverage.contains(rune);

  /// 移除字型沒有的字元（空白、換行等控制字元保留）。
  /// 有缺字時回呼 [onMissing]（由呼叫端統一寫 log）。
  String sanitize(String text, {void Function(String missing)? onMissing}) {
    final out = StringBuffer();
    final missing = StringBuffer();
    for (final rune in text.runes) {
      if (rune <= 0x20 || covers(rune)) {
        out.writeCharCode(rune);
      } else {
        missing.writeCharCode(rune);
      }
    }
    if (missing.isNotEmpty) onMissing?.call(missing.toString());
    return out.toString();
  }

  @visibleForTesting
  static void resetCache() => _cached = null;
}
