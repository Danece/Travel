import 'package:flutter/material.dart';

import 'app_tokens.dart';
import 'thick_shape.dart';

// ══════════════════════════════════════════════════════════════════════════════
// AppTheme：淺色（品牌色）、深色（不破版）、繽紛（保留原配色）
// ══════════════════════════════════════════════════════════════════════════════
//
// 三個主題共用 [_build]：同一套「厚度」外型（ThickShape）套在卡片、按鈕、
// 輸入框、chip、FAB 上，差別只在 ColorScheme 與 TmPalette 色票。
// 頁面裡的 Card / FilledButton / TextField 不用改程式就會換成新外型。

class AppTheme {
  AppTheme._();

  static ThemeData get light {
    final base = ColorScheme.fromSeed(seedColor: TmColors.primary);
    final cs = base.copyWith(
      primary: TmColors.primary,
      onPrimary: Colors.white,
      primaryContainer: TmColors.chipSelected,
      onPrimaryContainer: TmColors.primaryDark,
      secondaryContainer: TmColors.chipSelected,
      onSecondaryContainer: TmColors.primaryDark,
      surface: TmColors.background,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF0F7F4),
      surfaceContainer: TmColors.surface,
      surfaceContainerHigh: const Color(0xFFE6EEEB),
      surfaceContainerHighest: const Color(0xFFDFE9E5),
      onSurfaceVariant: TmColors.muted,
      outline: TmColors.borderStrong,
      outlineVariant: TmColors.border,
      surfaceTint: Colors.transparent,
    );
    return _build(cs, TmPalette.light);
  }

  static ThemeData get dark {
    final cs = ColorScheme.fromSeed(
      seedColor: TmColors.primary,
      brightness: Brightness.dark,
    ).copyWith(surfaceTint: Colors.transparent);
    return _build(cs, TmPalette.dark);
  }

  /// 繽紛主題：高飽和度多色彩（保留原配色，只套用厚度外型）
  static ThemeData get colorful {
    const cs = ColorScheme.light(
      // 主色：亮麗洋紅紫
      primary: Color(0xFFCC00DD),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFF5AAFF),
      onPrimaryContainer: Color(0xFF38003F),
      // 次色：活力橘
      secondary: Color(0xFFFF5500),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFFFCDB8),
      onSecondaryContainer: Color(0xFF3B0F00),
      // 三色：電光青藍
      tertiary: Color(0xFF0097C4),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFB3EEFF),
      onTertiaryContainer: Color(0xFF001E2C),
      // 錯誤色
      error: Color(0xFFB3261E),
      onError: Colors.white,
      errorContainer: Color(0xFFF9DEDC),
      onErrorContainer: Color(0xFF410E0B),
      // 背景 / 表面
      surface: Color(0xFFFFFBFF),
      onSurface: Color(0xFF1C1B1F),
      surfaceContainerHighest: Color(0xFFECDCF4),
      onSurfaceVariant: Color(0xFF4A454E),
      outline: Color(0xFF7B747F),
      outlineVariant: Color(0xFFCDC4D0),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: Color(0xFF322F35),
      onInverseSurface: Color(0xFFF5EFF7),
      inversePrimary: Color(0xFFEDABFF),
      surfaceTint: Colors.transparent,
    );
    return _build(cs, TmPalette.fromScheme(cs));
  }

  // ── 共用建構 ────────────────────────────────────────────────────────────────

  static ThemeData _build(ColorScheme cs, TmPalette p) {
    // 依按下狀態切換外型：按下時整顆下沉、底邊變細
    WidgetStateProperty<OutlinedBorder> pressable(ThickShape shape) =>
        WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.pressed) ? shape.pressed() : shape);

    final primaryShape = ThickShape.primaryButton(p);
    final secondaryShape = ThickShape.secondaryButton(p);

    final primaryStyle = ButtonStyle(
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: pressable(primaryShape),
      minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
      padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 20, vertical: 10)),
      textStyle: const WidgetStatePropertyAll(TextStyle(
          fontFamily: kBodyFontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 15)),
      animationDuration: TmDurations.press,
    );

    final fieldBorder = ThickInputBorder(
      borderSide: BorderSide(color: p.border, width: TmThickness.side),
      bottomColor: p.borderStrong,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      fontFamily: kBodyFontFamily,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: ThickShape.card(p),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: primaryStyle.copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.disabled) ? p.track : p.primary),
          foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.disabled) ? p.muted : Colors.white),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: primaryStyle.copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.disabled) ? p.track : p.primary),
          foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.disabled) ? p.muted : Colors.white),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: primaryStyle.copyWith(
          shape: pressable(secondaryShape),
          backgroundColor: WidgetStatePropertyAll(p.field),
          foregroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.disabled) ? p.muted : p.primary),
          // 外框由 ThickShape 自己畫，不讓 OutlinedButton 再蓋一層預設外框
          side: WidgetStatePropertyAll(
              BorderSide(color: p.primary, width: TmThickness.side)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: primaryShape,
        extendedTextStyle: const TextStyle(
            fontFamily: kBodyFontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 15),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.field,
        contentPadding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        disabledBorder: fieldBorder.copyWith(
            borderSide: BorderSide(
                color: p.border.withValues(alpha: 0.5),
                width: TmThickness.side)),
        focusedBorder: ThickInputBorder(
          borderSide: BorderSide(color: p.primary, width: TmThickness.side),
          bottomColor: p.primary,
          glowColor: p.primary.withValues(alpha: 0.15),
        ),
        errorBorder: ThickInputBorder(
          borderSide: BorderSide(color: cs.error, width: TmThickness.side),
          bottomColor: cs.error,
        ),
        focusedErrorBorder: ThickInputBorder(
          borderSide: BorderSide(color: cs.error, width: TmThickness.side),
          bottomColor: cs.error,
          glowColor: cs.error.withValues(alpha: 0.15),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: ThickShape.chip(p.border, bottom: p.borderStrong),
        side: BorderSide(color: p.border, width: TmThickness.side),
        backgroundColor: p.field,
        selectedColor: p.chipSelected,
        checkmarkColor: p.primary,
        labelStyle: TextStyle(
            fontFamily: kBodyFontFamily, color: cs.onSurface, fontSize: 13),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? p.chipSelected : p.field),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? p.primaryDark : cs.onSurface),
          side: WidgetStatePropertyAll(
              BorderSide(color: p.borderStrong, width: TmThickness.side)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(TmRadius.field))),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 78,
        backgroundColor: p.navBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: p.chipSelected,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              fontFamily: kBodyFontFamily,
              fontSize: 12,
              fontWeight: s.contains(WidgetState.selected)
                  ? FontWeight.w700
                  : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? p.primaryDark : p.muted,
            )),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? p.primaryDark : p.muted,
            )),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(TmRadius.sheet)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.background,
        surfaceTintColor: Colors.transparent,
        shape: ThickShape.card(p).copyWith(highlight: ThickHighlight.none),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.field,
        surfaceTintColor: Colors.transparent,
        shape: ThickShape(
          side: BorderSide(color: p.border, width: TmThickness.side),
          radius: TmRadius.field,
          bottomWidth: 3,
          bottomColor: p.borderStrong,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? p.primary : p.track),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? p.primaryDark : p.borderStrong),
        trackOutlineWidth: const WidgetStatePropertyAll(TmThickness.side),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.primary,
        linearTrackColor: p.track,
        circularTrackColor: p.track,
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1),
      listTileTheme: ListTileThemeData(iconColor: p.primary),
    );
  }
}
