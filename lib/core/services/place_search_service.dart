import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 地點搜尋：Google Places API (New) Text Search
// ══════════════════════════════════════════════════════════════════════════════
//
// - 只在使用者按下「搜尋」時呼叫一次（不做逐字自動完成）
// - Field mask 只要求名稱、地址、座標 → 計費 SKU 為 Text Search Pro
// - 呼叫前先經過 [PlaceSearchQuota] 檢核每日 / 每月次數，超過就不送出
// - 同一查詢（同語言、同附近區域）在 App 執行期間會快取，重複搜尋不計次
// - API 金鑰沿用 AndroidManifest 的 Google Maps 金鑰，由原生端取得；
//   若金鑰設了「Android 應用程式」限制，REST 呼叫需附上套件名稱與簽章 SHA-1

/// 地點搜尋失敗（網路錯誤、逾時、伺服器錯誤、未設定金鑰）
class PlaceSearchException implements Exception {
  const PlaceSearchException(this.message);
  final String message;

  @override
  String toString() => 'PlaceSearchException: $message';
}

/// 搜尋次數已達 App 自訂上限（或 Google Cloud 端配額用完）
class PlaceSearchQuotaExceeded extends PlaceSearchException {
  const PlaceSearchQuotaExceeded({required this.daily, required this.limit})
      : super('quota exceeded');

  /// true：今日上限；false：本月上限
  final bool daily;

  /// 觸發的上限次數（Google 端配額用完時為 0）
  final int limit;
}

/// 一筆地點搜尋結果
class PlaceSearchResult {
  const PlaceSearchResult({
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  /// 地點名稱（例如「台北101」）；預填為行程地點名稱
  final String name;

  /// 完整地址（顯示在名稱下方，協助分辨同名地點）
  final String address;

  final double latitude;
  final double longitude;
}

/// 解析 Places API (New) `places:searchText` 的回應。
///
/// - 名稱取 `displayName.text`；空白時取地址
/// - 缺座標的項目略過；格式錯誤或沒有 `places` 時回傳空清單
List<PlaceSearchResult> parseGooglePlacesResults(String body) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } catch (_) {
    return const [];
  }
  if (json is! Map) return const [];
  final places = json['places'];
  if (places is! List) return const [];
  final results = <PlaceSearchResult>[];
  for (final item in places) {
    if (item is! Map) continue;
    final location = item['location'];
    if (location is! Map) continue;
    final lat = (location['latitude'] as num?)?.toDouble();
    final lng = (location['longitude'] as num?)?.toDouble();
    if (lat == null || lng == null) continue;
    final address = (item['formattedAddress'] as String?)?.trim() ?? '';
    final display = item['displayName'];
    var name = display is Map ? (display['text'] as String?)?.trim() ?? '' : '';
    if (name.isEmpty) name = address;
    if (name.isEmpty) continue;
    results.add(PlaceSearchResult(
      name: name,
      address: address,
      latitude: lat,
      longitude: lng,
    ));
  }
  return results;
}

// ── 用量檢核 ──────────────────────────────────────────────────────────────────

/// 本機搜尋次數上限檢核。
///
/// Google 每月免費額度（Text Search Pro）約 5,000 次，這裡預留安全餘裕：
///   - 每月最多 [monthlyLimit] 次
///   - 每日最多 [dailyLimit] 次（避免單日誤觸大量用掉整月額度）
///
/// 計數以美國太平洋時間（UTC-8）切日 / 切月，與 Google 計費週期一致；
/// 夏令時間時會比實際晚 1 小時切換，只會更保守。
/// 「送出前」先計次，即使請求失敗也算一次（保守估計）。
///
/// 注意：計數存在這台手機上，重新安裝或多台裝置不會合併計算；
/// 真正的硬上限請在 Google Cloud 主控台設定 API 配額。
class PlaceSearchQuota {
  PlaceSearchQuota({
    this.monthlyLimit = 4000,
    this.dailyLimit = 150,
    DateTime Function()? clock,
    Future<SharedPreferences> Function()? prefs,
  })  : _clock = clock ?? DateTime.now,
        _prefs = prefs ?? SharedPreferences.getInstance;

  final int monthlyLimit;
  final int dailyLimit;
  final DateTime Function() _clock;
  final Future<SharedPreferences> Function() _prefs;

  static const _keyMonth = 'place_search_quota_month'; // 'yyyy-MM'
  static const _keyMonthCount = 'place_search_quota_month_count';
  static const _keyDay = 'place_search_quota_day'; // 'yyyy-MM-dd'
  static const _keyDayCount = 'place_search_quota_day_count';

  /// 太平洋時間（固定 UTC-8）的日期字串
  (String month, String day) _periods() {
    final t = _clock().toUtc().subtract(const Duration(hours: 8));
    String two(int n) => n.toString().padLeft(2, '0');
    final month = '${t.year}-${two(t.month)}';
    return (month, '$month-${two(t.day)}');
  }

  /// 目前用量（本月、今日）
  Future<({int month, int day})> usage() async {
    final p = await _prefs();
    final (month, day) = _periods();
    return (
      month: p.getString(_keyMonth) == month ? p.getInt(_keyMonthCount) ?? 0 : 0,
      day: p.getString(_keyDay) == day ? p.getInt(_keyDayCount) ?? 0 : 0,
    );
  }

  /// 預扣一次；已達上限時拋出 [PlaceSearchQuotaExceeded]，不計次
  Future<void> reserve() async {
    final p = await _prefs();
    final (month, day) = _periods();
    final used = await usage();
    if (used.month >= monthlyLimit) {
      throw PlaceSearchQuotaExceeded(daily: false, limit: monthlyLimit);
    }
    if (used.day >= dailyLimit) {
      throw PlaceSearchQuotaExceeded(daily: true, limit: dailyLimit);
    }
    await p.setString(_keyMonth, month);
    await p.setInt(_keyMonthCount, used.month + 1);
    await p.setString(_keyDay, day);
    await p.setInt(_keyDayCount, used.day + 1);
  }
}

// ── 金鑰設定 ──────────────────────────────────────────────────────────────────

/// 呼叫 Places API 所需的金鑰與 Android 應用程式識別
class GooglePlacesConfig {
  const GooglePlacesConfig({
    required this.apiKey,
    this.packageName = '',
    this.certSha1 = '',
  });

  final String apiKey;

  /// 金鑰若限制 Android 應用程式，需附上 X-Android-Package / X-Android-Cert
  final String packageName;
  final String certSha1;
}

/// 從原生端讀取 AndroidManifest 中的 Maps 金鑰與 App 簽章 SHA-1
Future<GooglePlacesConfig> loadGooglePlacesConfigFromPlatform() async {
  const channel = MethodChannel('com.travelmark.app/places');
  final map = await channel.invokeMapMethod<String, String>('getConfig');
  return GooglePlacesConfig(
    apiKey: map?['apiKey'] ?? '',
    packageName: map?['packageName'] ?? '',
    certSha1: map?['certSha1'] ?? '',
  );
}

// ── 搜尋服務 ──────────────────────────────────────────────────────────────────

class PlaceSearchService {
  PlaceSearchService({
    PlaceSearchQuota? quota,
    Future<GooglePlacesConfig> Function()? loadConfig,
    http.Client? client,
  })  : quota = quota ?? PlaceSearchQuota(),
        _loadConfig = loadConfig ?? loadGooglePlacesConfigFromPlatform,
        _client = client;

  static final instance = PlaceSearchService();

  static const _endpoint = 'https://places.googleapis.com/v1/places:searchText';

  /// 只要名稱、地址、座標：維持在 Text Search Pro 計費等級
  static const fieldMask =
      'places.displayName,places.formattedAddress,places.location';

  /// 偏好搜尋範圍半徑（公尺，API 上限 50 公里）
  static const biasRadiusMeters = 50000.0;

  static const _maxCacheEntries = 30;

  final PlaceSearchQuota quota;
  final Future<GooglePlacesConfig> Function() _loadConfig;
  final http.Client? _client;

  GooglePlacesConfig? _config;
  final _cache = <String, List<PlaceSearchResult>>{};

  /// 依地點名稱搜尋，最多 [limit] 筆。
  ///
  /// [languageCode] 決定結果語言（'zh-TW' / 'en'）；
  /// [biasLat] / [biasLng] 為目前地圖中心，優先列出附近 50 公里內的地點。
  /// 失敗拋出 [PlaceSearchException]；超過次數上限拋出 [PlaceSearchQuotaExceeded]。
  Future<List<PlaceSearchResult>> search(
    String query, {
    String languageCode = 'zh-TW',
    double? biasLat,
    double? biasLng,
    int limit = 6,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];

    // 快取鍵：查詢字 + 語言 + 約 0.1 度（約 10 公里）的區域
    String r(double? v) => v == null ? '-' : v.toStringAsFixed(1);
    final cacheKey = '${q.toLowerCase()}|$languageCode|${r(biasLat)},${r(biasLng)}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final config = await _getConfig();
    await quota.reserve();

    final body = <String, Object>{
      'textQuery': q,
      'languageCode': languageCode,
      'regionCode': 'TW',
      'pageSize': limit,
      if (biasLat != null && biasLng != null)
        'locationBias': {
          'circle': {
            'center': {'latitude': biasLat, 'longitude': biasLng},
            'radius': biasRadiusMeters,
          },
        },
    };

    final http.Response response;
    try {
      final post = _client?.post ?? http.post;
      response = await post(
        Uri.parse(_endpoint),
        headers: {
          'Content-Type': 'application/json',
          'X-Goog-Api-Key': config.apiKey,
          'X-Goog-FieldMask': fieldMask,
          if (config.packageName.isNotEmpty)
            'X-Android-Package': config.packageName,
          if (config.certSha1.isNotEmpty) 'X-Android-Cert': config.certSha1,
        },
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 10));
    } catch (e) {
      throw PlaceSearchException('$e');
    }

    final text = utf8.decode(response.bodyBytes);
    if (response.statusCode == 429) {
      // Google Cloud 端設定的配額已用完
      throw const PlaceSearchQuotaExceeded(daily: true, limit: 0);
    }
    if (response.statusCode != 200) {
      // 金鑰限制、未啟用 API 等設定問題會出現在這裡，方便 adb logcat 排查
      debugPrint('Places 搜尋失敗 HTTP ${response.statusCode}: $text');
      throw PlaceSearchException('HTTP ${response.statusCode}');
    }

    final results = parseGooglePlacesResults(text);
    if (_cache.length >= _maxCacheEntries) _cache.remove(_cache.keys.first);
    _cache[cacheKey] = results;
    return results;
  }

  Future<GooglePlacesConfig> _getConfig() async {
    final cached = _config;
    if (cached != null) return cached;
    final GooglePlacesConfig config;
    try {
      config = await _loadConfig();
    } catch (e) {
      throw PlaceSearchException('無法取得 API 金鑰：$e');
    }
    if (config.apiKey.isEmpty) {
      throw const PlaceSearchException('未設定 API 金鑰');
    }
    return _config = config;
  }
}
