// a. haversineMeters：已知兩點距離誤差在 1% 內，同點距離為 0

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/utils/geo_utils.dart';

void main() {
  /// 與期望值的相對誤差在 1% 內
  Matcher within1Percent(double expected) =>
      inInclusiveRange(expected * 0.99, expected * 1.01);

  test('同一點距離為 0', () {
    expect(haversineMeters(25.0339639, 121.5644722, 25.0339639, 121.5644722),
        0);
    expect(haversineMeters(0, 0, 0, 0), 0);
  });

  test('倫敦 → 巴黎約 343.5 公里', () {
    expect(haversineMeters(51.5074, -0.1278, 48.8566, 2.3522),
        within1Percent(343500));
  });

  test('台北 101 → 東京鐵塔約 2,100 公里', () {
    // 參考值：大圓距離約 2,104 公里
    expect(haversineMeters(25.0339639, 121.5644722, 35.6585805, 139.7454329),
        within1Percent(2104000));
  });

  test('赤道上經度 1 度約 111.2 公里；緯度 0.001 度約 111 公尺', () {
    expect(haversineMeters(0, 0, 0, 1), within1Percent(111195));
    expect(haversineMeters(24.75, 121.75, 24.751, 121.75), within1Percent(111.2));
  });

  test('距離對稱', () {
    final a = haversineMeters(24.75, 121.75, 24.76, 121.77);
    final b = haversineMeters(24.76, 121.77, 24.75, 121.75);
    expect(a, closeTo(b, 1e-6));
  });
}
