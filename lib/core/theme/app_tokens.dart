import 'package:flutter/material.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 設計 token（1.9.0「旅途」改版）
// ══════════════════════════════════════════════════════════════════════════════
//
// 所有顏色、圓角、厚度集中在這裡，各頁與共用元件一律引用，不在頁面裡寫死數值。
//
// 「厚度」是這套設計的核心語彙：卡片、按鈕、輸入框、chip 都是
// 「1.5dp 外框 + 更粗的底邊」，不是陰影（見 thick_shape.dart）。

/// App 顯示名稱（中英文介面都用「旅途」）與英文副標
const String kAppName = '旅途';
const String kAppNameLatin = 'TRAVELMARK';

/// 印章 Logo 圖檔（透明底）
const String kLogoStampAsset = 'assets/images/logo_stamp.png';

/// 內文字型（pubspec 註冊的 Noto Sans TC）
const String kBodyFontFamily = 'NotoSansTC';

/// 襯線字（Logo 文字、標記名稱）：不內嵌字型，交給系統的襯線體
/// （Android 為 Noto Serif CJK）；找不到時退回內文字型
const List<String> kSerifFontFallback = ['serif', 'Noto Serif CJK TC'];

/// 品牌固定色（不隨主題變動）
abstract final class TmColors {
  static const primary = Color(0xFF006B5E);
  static const primaryDark = Color(0xFF00473F);

  /// 進度條／漸層的亮端
  static const primaryBright = Color(0xFF0A8C7C);
  static const background = Color(0xFFF3FAF7);
  static const surface = Color(0xFFECF3F0);
  static const border = Color(0xFFBFD0CA);
  static const borderStrong = Color(0xFF9DB3AB);
  static const muted = Color(0xFF5A6A65);
  static const chipSelected = Color(0xFFC9E8E1);
  static const track = Color(0xFFD5E3DE);
  static const navBackground = Color(0xFFE7EFEC);

  /// 印章朱紅：評分印章唯一的顏色來源。實機若太搶，只改這一個常數
  static const seal = Color(0xFFD2452B);

  /// 未蓋印章的虛線圈
  static const sealEmpty = Color(0xFF9DB3AB);

  /// 種類圖示方塊的底色與邊框
  static const tileBackground = Color(0xFFE3F1ED);
  static const tileBorder = Color(0xFFB9D8D0);

  /// 地圖標記光暈金
  static const glowGold = Color(0xFFFFC93C);
  static const glowOrange = Color(0xFFFF9800);

  /// 圖表長條（花費分類／每日）
  static const chartBright = Color(0xFF3D6F8F);
  static const chartDeep = Color(0xFF2F5D7C);

  /// 原生啟動畫面與 App icon 的米色底
  static const paper = Color(0xFFFBF6E8);
}

/// 圓角
abstract final class TmRadius {
  static const double card = 18;
  static const double button = 16;
  static const double field = 14;
  static const double chip = 11;
  static const double sheet = 26;
  static const double tile = 13;
}

/// 厚度（外框與底邊寬度）
abstract final class TmThickness {
  static const double side = 1.5;
  static const double cardBottom = 5;
  static const double primaryBottom = 5;
  static const double secondaryBottom = 4;
  static const double fieldBottom = 4;
  static const double chipBottom = 2.5;

  /// 按下時底邊縮到的寬度（整顆同時下沉「原底邊 − 這個值」）
  static const double pressedBottom = 2;
}

/// 動畫時間
abstract final class TmDurations {
  static const press = Duration(milliseconds: 100);
  static const ring = Duration(milliseconds: 500);
}

// ── 主題相關的色票 ────────────────────────────────────────────────────────────
//
// 淺色用上面的品牌色；深色只求不破版；「繽紛」主題保留原本配色，
// 只套用厚度外型，所以三組色票都由這個 ThemeExtension 提供，
// 共用元件一律透過 TmPalette.of(context) 取色。

@immutable
class TmPalette extends ThemeExtension<TmPalette> {
  const TmPalette({
    required this.primary,
    required this.primaryDark,
    required this.primaryBright,
    required this.background,
    required this.surface,
    required this.field,
    required this.border,
    required this.borderStrong,
    required this.muted,
    required this.chipSelected,
    required this.track,
    required this.navBackground,
    required this.highlight,
  });

  final Color primary;
  final Color primaryDark;
  final Color primaryBright;
  final Color background;

  /// 卡片底色
  final Color surface;

  /// 輸入框／次按鈕底色
  final Color field;
  final Color border;
  final Color borderStrong;
  final Color muted;
  final Color chipSelected;
  final Color track;
  final Color navBackground;

  /// 卡片頂部內側高光
  final Color highlight;

  static const light = TmPalette(
    primary: TmColors.primary,
    primaryDark: TmColors.primaryDark,
    primaryBright: TmColors.primaryBright,
    background: TmColors.background,
    surface: TmColors.surface,
    field: Colors.white,
    border: TmColors.border,
    borderStrong: TmColors.borderStrong,
    muted: TmColors.muted,
    chipSelected: TmColors.chipSelected,
    track: TmColors.track,
    navBackground: TmColors.navBackground,
    highlight: Color(0xF2FFFFFF),
  );

  /// 深色：只求不破版（正式深色配色另行討論）
  static const dark = TmPalette(
    primary: Color(0xFF5FD3BF),
    primaryDark: Color(0xFF2E9E8C),
    primaryBright: Color(0xFF7FE0CF),
    background: Color(0xFF0F1513),
    surface: Color(0xFF1A2220),
    field: Color(0xFF222C29),
    border: Color(0xFF34423E),
    borderStrong: Color(0xFF465853),
    muted: Color(0xFFA3B3AE),
    chipSelected: Color(0xFF1F4A43),
    track: Color(0xFF2A3532),
    navBackground: Color(0xFF151C1A),
    highlight: Color(0x14FFFFFF),
  );

  /// 由既有配色推導（「繽紛」主題：保留原配色，只套厚度外型）
  factory TmPalette.fromScheme(ColorScheme cs) => TmPalette(
        primary: cs.primary,
        primaryDark: Color.lerp(cs.primary, Colors.black, 0.32)!,
        primaryBright: Color.lerp(cs.primary, Colors.white, 0.18)!,
        background: cs.surface,
        surface: Color.lerp(cs.surface, cs.surfaceContainerHighest, 0.45)!,
        field: Colors.white,
        border: cs.outlineVariant,
        borderStrong: cs.outline,
        muted: cs.onSurfaceVariant,
        chipSelected: cs.primaryContainer,
        track: cs.surfaceContainerHighest,
        navBackground: cs.surfaceContainerHighest,
        highlight: const Color(0xF2FFFFFF),
      );

  /// 取得目前主題的色票；主題沒掛上時（例如單獨測試元件）退回淺色
  static TmPalette of(BuildContext context) =>
      Theme.of(context).extension<TmPalette>() ?? light;

  /// 進度條填色：亮端 → 主色，水平漸層
  LinearGradient get progressGradient =>
      LinearGradient(colors: [primaryBright, primary]);

  @override
  TmPalette copyWith({
    Color? primary,
    Color? primaryDark,
    Color? primaryBright,
    Color? background,
    Color? surface,
    Color? field,
    Color? border,
    Color? borderStrong,
    Color? muted,
    Color? chipSelected,
    Color? track,
    Color? navBackground,
    Color? highlight,
  }) =>
      TmPalette(
        primary: primary ?? this.primary,
        primaryDark: primaryDark ?? this.primaryDark,
        primaryBright: primaryBright ?? this.primaryBright,
        background: background ?? this.background,
        surface: surface ?? this.surface,
        field: field ?? this.field,
        border: border ?? this.border,
        borderStrong: borderStrong ?? this.borderStrong,
        muted: muted ?? this.muted,
        chipSelected: chipSelected ?? this.chipSelected,
        track: track ?? this.track,
        navBackground: navBackground ?? this.navBackground,
        highlight: highlight ?? this.highlight,
      );

  @override
  TmPalette lerp(TmPalette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return TmPalette(
      primary: l(primary, other.primary),
      primaryDark: l(primaryDark, other.primaryDark),
      primaryBright: l(primaryBright, other.primaryBright),
      background: l(background, other.background),
      surface: l(surface, other.surface),
      field: l(field, other.field),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      muted: l(muted, other.muted),
      chipSelected: l(chipSelected, other.chipSelected),
      track: l(track, other.track),
      navBackground: l(navBackground, other.navBackground),
      highlight: l(highlight, other.highlight),
    );
  }
}
