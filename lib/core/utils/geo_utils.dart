import 'dart:math' as math;

// ── 地理計算工具（純函式，不依賴 Flutter 或外掛）──────────────────────────────

/// 地球平均半徑（公尺）
const double kEarthRadiusMeters = 6371008.8;

/// 以 Haversine 公式計算兩個經緯度座標之間的大圓距離（公尺）。
///
/// 輸入為十進位度數；同一點回傳 0。
/// 誤差主要來自把地球視為正球體，一般距離下約在 0.5% 以內。
double haversineMeters(double lat1, double lng1, double lat2, double lng2) {
  double rad(double deg) => deg * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
  // clamp：浮點誤差可能讓 a 略大於 1，避免 asin 回傳 NaN
  final c = 2 * math.asin(math.sqrt(a.clamp(0.0, 1.0)));
  return kEarthRadiusMeters * c;
}
