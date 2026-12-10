import 'package:flutter/material.dart';

import '../../domain/entities/trip_status.dart';

// ── 旅程狀態的顏色（集中定義）──────────────────────────────────────────────────
//
// 規劃中＝藍、進行中＝綠、已完成＝灰。旅程清單的左側色條、狀態標籤，
// 以及旅程詳情頁頂部的狀態標籤都使用這裡的顏色。
// 顏色一律搭配文字標籤（TripL10n.tripStatusLabel）使用，不單靠顏色表達狀態。
//
// 對比（測試中驗證）：
//   - 標籤文字對標籤底色 ≥ 4.5:1（WCAG AA 一般文字）
//   - 色條對卡片底色（淺色：白、深色：#1C1B1F）≥ 3:1（WCAG 非文字元素）

class TripStatusColors {
  const TripStatusColors({
    required this.bar,
    required this.chipBackground,
    required this.chipForeground,
  });

  /// 清單左側色條
  final Color bar;

  /// 狀態標籤底色
  final Color chipBackground;

  /// 狀態標籤文字
  final Color chipForeground;
}

/// 依狀態與明暗模式取得顏色
TripStatusColors tripStatusColors(TripStatus status, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return switch (status) {
    TripStatus.planning => dark
        ? const TripStatusColors(
            bar: Color(0xFF64B5F6), // blue 300
            chipBackground: Color(0xFF0D47A1), // blue 900
            chipForeground: Color(0xFFE3F2FD), // blue 50
          )
        : const TripStatusColors(
            bar: Color(0xFF1E88E5), // blue 600
            chipBackground: Color(0xFFE3F2FD), // blue 50
            chipForeground: Color(0xFF0D47A1), // blue 900
          ),
    TripStatus.ongoing => dark
        ? const TripStatusColors(
            bar: Color(0xFF81C784), // green 300
            chipBackground: Color(0xFF1B5E20), // green 900
            chipForeground: Color(0xFFE8F5E9), // green 50
          )
        : const TripStatusColors(
            bar: Color(0xFF2E7D32), // green 800
            chipBackground: Color(0xFFE8F5E9), // green 50
            chipForeground: Color(0xFF1B5E20), // green 900
          ),
    TripStatus.done => dark
        ? const TripStatusColors(
            bar: Color(0xFF9E9E9E), // grey 500
            chipBackground: Color(0xFF424242), // grey 800
            chipForeground: Color(0xFFEEEEEE), // grey 200
          )
        : const TripStatusColors(
            bar: Color(0xFF757575), // grey 600
            chipBackground: Color(0xFFEEEEEE), // grey 200
            chipForeground: Color(0xFF424242), // grey 800
          ),
  };
}
