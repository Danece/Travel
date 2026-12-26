import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

// ══════════════════════════════════════════════════════════════════════════════
// 疊加標記的座標換算（Web Mercator，邏輯像素）
// ══════════════════════════════════════════════════════════════════════════════
//
// Google Maps 在縮放等級 z 時，整個世界寬 256·2^z dp。
// 只要地圖不旋轉、不傾斜（疊加樣式時關閉這兩種手勢），
// 標記在畫面上的位置可以由「鏡頭中心＋縮放」同步算出，
// 不必每幀呼叫非同步的 getScreenCoordinate。

/// 世界座標（以縮放 0 為單位，0–256）
Offset worldPointZ0(double latitude, double longitude) {
  // Mercator 在極區無限大，夾在 ±85.05113°
  final lat = latitude.clamp(-85.05112878, 85.05112878);
  final sinLat = math.sin(lat * math.pi / 180);
  final x = (longitude + 180) / 360 * 256;
  final y = (0.5 - math.log((1 + sinLat) / (1 - sinLat)) / (4 * math.pi)) * 256;
  return Offset(x, y);
}

/// 鏡頭狀態（只需中心與縮放；疊加樣式下地圖不旋轉、不傾斜）
class MapViewport {
  const MapViewport({
    required this.latitude,
    required this.longitude,
    required this.zoom,
    required this.size,
  });

  final double latitude;
  final double longitude;
  final double zoom;

  /// 地圖元件的大小（邏輯像素）
  final Size size;

  /// 目前縮放下世界的寬度（dp）
  double get worldSize => 256 * math.pow(2, zoom).toDouble();

  /// 中心點的世界座標（目前縮放）
  Offset get _centerWorld =>
      worldPointZ0(latitude, longitude) * (worldSize / 256);

  /// 經緯度 → 畫面座標（左上角為原點）。經度跨越 ±180° 時取最近的一份世界。
  Offset project(double lat, double lng) {
    final scale = worldSize / 256;
    final p = worldPointZ0(lat, lng) * scale;
    final c = _centerWorld;
    var dx = p.dx - c.dx;
    final w = worldSize;
    if (dx > w / 2) dx -= w;
    if (dx < -w / 2) dx += w;
    return Offset(dx + size.width / 2, p.dy - c.dy + size.height / 2);
  }

  /// 畫面座標是否在可視範圍（含外擴 [margin]）
  bool isVisible(Offset screen, {double margin = 0}) =>
      screen.dx >= -margin &&
      screen.dy >= -margin &&
      screen.dx <= size.width + margin &&
      screen.dy <= size.height + margin;

  /// 經緯度在目前縮放下的世界座標（叢集分格用：平移時不變）
  Offset worldPoint(double lat, double lng) =>
      worldPointZ0(lat, lng) * (worldSize / 256);
}
