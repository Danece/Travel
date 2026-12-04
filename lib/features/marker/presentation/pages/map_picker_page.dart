import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/geocoding_service.dart';
import '../../../../core/services/place_search_service.dart';
import '../models/map_picker_result.dart';
import '../widgets/place_search_bar.dart';

// ── 地圖選點頁面 ───────────────────────────────────────────────────────────
//
// 使用流程：
//   1. 開啟頁面時呼叫 GPS，取得當前位置並移動鏡頭
//   2. 使用者拖動地圖，中央 pin 固定，底部即時顯示座標
//   3. 點擊「確認此位置」→ 呼叫 Geocoding API 偵測國家（最多等 5 秒）
//   4. Navigator.pop() 回傳 MapPickerResult（含座標與偵測到的國家）
//
// enableSearch = true 時（行程「從地圖新增」），上方多一個地點搜尋欄：
//   輸入名稱 → 搜尋 → 點選結果 → 地圖移到該地點（放大到 16）
//   確認時若地圖中心仍在該地點 30 公尺內，一併帶回地點名稱（預填行程地點名稱）
//
// 呼叫範例：
//   final result = await Navigator.of(context).push<MapPickerResult>(
//     MaterialPageRoute(builder: (_) => const MapPickerPage()),
//   );
//   if (result != null) {
//     print(result.latLng);          // LatLng
//     print(result.detectedCountry); // '台灣' 或 null
//   }

class MapPickerPage extends ConsumerStatefulWidget {
  const MapPickerPage({super.key, this.enableSearch = false});

  /// 是否在地圖上方顯示地點搜尋欄（行程「從地圖新增」使用）
  final bool enableSearch;

  @override
  ConsumerState<MapPickerPage> createState() => _MapPickerPageState();
}

/// 搜尋選到的地點離目前地圖中心多遠（公尺）以內，仍視為「就是這個地點」
const double kPlaceNameKeepDistanceMeters = 30;

/// 確認位置時要帶回的地點名稱：搜尋選到的地點，且地圖中心仍在它附近才帶回；
/// 使用者之後把地圖拖到別處時不帶（名稱已不符合）
String? placeNameIfStillAt(PlaceSearchResult? place, LatLng current,
    {double maxMeters = kPlaceNameKeepDistanceMeters}) {
  if (place == null) return null;
  final meters = Geolocator.distanceBetween(
      place.latitude, place.longitude, current.latitude, current.longitude);
  return meters <= maxMeters ? place.name : null;
}

class _MapPickerPageState extends ConsumerState<MapPickerPage> {
  // 預設座標：台北 101（無法取得 GPS 時的 fallback）
  static const _defaultLatLng = LatLng(25.0330, 121.5654);
  static const _defaultZoom = 15.0;

  GoogleMapController? _mapController;

  /// 目前地圖中心座標（隨 onCameraMove 即時更新）
  LatLng _currentLatLng = _defaultLatLng;

  /// 是否正在取得 GPS 位置
  bool _isLocating = true;

  /// 是否正在呼叫 Geocoding API 偵測國家（顯示確認按鈕 loading 狀態）
  bool _isDetecting = false;

  /// 位置權限是否被拒絕（決定是否顯示 myLocationButton）
  bool _locationDenied = false;

  /// 最近一次從搜尋結果選到的地點（確認時用來帶回名稱）
  PlaceSearchResult? _searchedPlace;

  /// 使用者已選了搜尋結果：GPS 定位晚回來時不要把地圖拉走
  bool _userPicked = false;

  /// 選了搜尋結果：移動地圖到該地點並放大
  void _onPlaceSelected(PlaceSearchResult place) {
    final target = LatLng(place.latitude, place.longitude);
    setState(() {
      _searchedPlace = place;
      _userPicked = true;
      _currentLatLng = target;
    });
    _mapController?.animateCamera(CameraUpdate.newLatLngZoom(target, 16));
  }

  Future<List<PlaceSearchResult>> _search(String query) {
    final isEn = AppLocalizations.of(context).isEn;
    // 以目前地圖中心為偏好範圍，優先列出附近的地點
    return PlaceSearchService.instance.search(
      query,
      languageCode: isEn ? 'en' : 'zh-TW',
      biasLat: _currentLatLng.latitude,
      biasLng: _currentLatLng.longitude,
    );
  }

  // ── 生命週期 ────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    // 頁面建立後立即嘗試取得 GPS 位置
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLocation());
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  // ── GPS 初始化流程 ────────────────────────────────────────────────────────

  /// 完整的位置初始化：確認服務 → 請求權限 → 取得座標 → 移動鏡頭
  Future<void> _initLocation() async {
    if (!mounted) return;
    setState(() {
      _isLocating = true;
      _locationDenied = false;
    });

    // 1. 確認裝置 GPS 服務是否開啟
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _handleLocationUnavailable('GPS 服務未開啟，請先至設定啟用位置服務。');
      return;
    }

    // 2. 透過 permission_handler 請求位置權限
    final granted = await _requestLocationPermission();
    if (!granted) {
      _handleLocationUnavailable(null);
      return;
    }

    // 3. 取得目前 GPS 座標
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      // 定位期間使用者已從搜尋選了地點：不要覆蓋
      if (_userPicked) {
        setState(() => _isLocating = false);
        return;
      }

      final latLng = LatLng(position.latitude, position.longitude);
      setState(() {
        _currentLatLng = latLng;
        _isLocating = false;
      });
      // 移動地圖鏡頭至目前位置
      _mapController?.animateCamera(CameraUpdate.newLatLng(latLng));
    } on LocationServiceDisabledException {
      _handleLocationUnavailable('GPS 服務已關閉，請重新開啟後再試。');
    } catch (_) {
      // 定位逾時或其他錯誤，使用預設座標繼續
      if (mounted) setState(() => _isLocating = false);
    }
  }

  /// 位置無法取得時的統一處理
  void _handleLocationUnavailable(String? message) {
    if (!mounted) return;
    setState(() {
      _isLocating = false;
      _locationDenied = true;
    });
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
      );
    }
  }

  // ── 權限請求（permission_handler）────────────────────────────────────────

  /// 使用 permission_handler 請求位置權限，
  /// 永久拒絕時顯示引導對話框，回傳是否已取得權限
  Future<bool> _requestLocationPermission() async {
    // 先查詢目前狀態，避免重複彈出系統對話框
    PermissionStatus status = await Permission.location.status;

    if (status.isGranted) return true;

    // 向系統請求權限（第一次會彈出系統對話框）
    status = await Permission.location.request();

    if (status.isGranted) return true;

    // 使用者永久拒絕：引導至系統設定手動開啟
    if (status.isPermanentlyDenied && mounted) {
      await _showPermissionDeniedDialog();
    }

    return false;
  }

  /// 權限永久拒絕對話框
  Future<void> _showPermissionDeniedDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.location_off_outlined, size: 40),
        title: const Text('需要位置權限'),
        content: const Text(
          '地圖選點功能需要存取您的 GPS 位置。\n\n'
          '請前往「系統設定 → 應用程式 → Travel Mark → 位置」，'
          '將權限設定為「使用 App 時」後再試一次。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍後再說'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              // permission_handler 提供，開啟 App 的系統設定頁面
              openAppSettings();
            },
            child: const Text('開啟設定'),
          ),
        ],
      ),
    );
  }

  // ── 確認位置並偵測國家 ────────────────────────────────────────────────────

  /// 點擊「確認此位置」的處理流程：
  ///   1. 顯示 loading 狀態，防止重複點擊
  ///   2. 呼叫 Geocoding API 取得國家名稱（最多等待 5 秒）
  ///   3. 將座標與偵測結果包裝為 MapPickerResult 後 pop
  Future<void> _onConfirmLocation() async {
    if (_isDetecting) return;
    setState(() => _isDetecting = true);

    final service = ref.read(geocodingServiceProvider);

    // 超過 5 秒則放棄偵測，detectedCountry 以 null 回傳，不阻擋使用者
    final detectedCountry = await service
        .getCountryFromCoordinates(
          _currentLatLng.latitude,
          _currentLatLng.longitude,
        )
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => null,
        );

    if (!mounted) return;

    Navigator.of(context).pop(
      MapPickerResult(
        latLng: _currentLatLng,
        detectedCountry: detectedCountry,
        placeName: placeNameIfStillAt(_searchedPlace, _currentLatLng),
      ),
    );
  }

  // ── 建構 UI ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('選取地點'),
        actions: [
          // 重新定位按鈕
          IconButton(
            tooltip: '定位到目前位置',
            // 使用者主動按定位：即使之前選過搜尋結果，也移到目前位置
            onPressed: _isLocating
                ? null
                : () {
                    _userPicked = false;
                    _initLocation();
                  },
            icon: _isLocating
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
          ),
        ],
      ),
      body: Stack(
        children: [
          // ── Google Map ────────────────────────────────────────────────
          GoogleMap(
            initialCameraPosition: const CameraPosition(
              target: _defaultLatLng,
              zoom: _defaultZoom,
            ),
            onMapCreated: (controller) => _mapController = controller,
            // 顯示使用者藍點（需位置權限）
            myLocationEnabled: !_locationDenied,
            // 停用內建定位按鈕，改用 AppBar 自訂按鈕
            myLocationButtonEnabled: false,
            // 停用原生縮放按鈕（使用手勢縮放）
            zoomControlsEnabled: false,
            // 地圖移動時即時更新底部座標文字
            onCameraMove: (position) {
              setState(() => _currentLatLng = position.target);
            },
          ),

          // ── 中央固定 Pin（IgnorePointer 確保觸控事件穿透至地圖）──────
          IgnorePointer(
            child: Center(
              child: Transform.translate(
                // 將 pin 向上偏移，使尖端對齊地圖中心點
                offset: const Offset(0, -26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 紅色位置 pin 圖示
                    Icon(
                      Icons.location_pin,
                      size: 52,
                      color: Colors.red[700],
                    ),
                    // pin 底部的橢圓陰影（視覺回饋，讓 pin 看起來「立」在地圖上）
                    Container(
                      width: 12,
                      height: 6,
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── 定位中提示橫幅（取得 GPS 期間顯示；有搜尋欄時放在搜尋欄下方）──
          if (_isLocating)
            Positioned(
              top: widget.enableSearch ? 80 : 16,
              left: 0,
              right: 0,
              child: const Center(child: _LocatingBanner()),
            ),

          // ── 地點搜尋欄（最後加入 Stack，結果清單疊在橫幅與地圖之上）──────
          if (widget.enableSearch)
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: PlaceSearchBar(
                search: _search,
                onSelected: _onPlaceSelected,
              ),
            ),

          // ── 底部座標面板 + 確認按鈕 ───────────────────────────────────
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BottomPanel(
              latLng: _currentLatLng,
              isDetecting: _isDetecting,
              onConfirm: _onConfirmLocation,
            ),
          ),
        ],
      ),
    );
  }
}

// ── 私有子元件 ───────────────────────────────────────────────────────────────

/// 定位中提示橫幅（圓角 Pill 樣式）
class _LocatingBanner extends StatelessWidget {
  const _LocatingBanner();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black87,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
            SizedBox(width: 8),
            Text(
              '正在取得目前位置…',
              style: TextStyle(color: Colors.white, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

/// 底部面板：顯示目前座標 + 確認按鈕
///
/// [isDetecting] 為 true 時，確認按鈕顯示 loading 並禁止點擊，
/// 防止使用者在 Geocoding API 回應前重複觸發。
class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.latLng,
    required this.isDetecting,
    required this.onConfirm,
  });

  final LatLng latLng;
  final bool isDetecting;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    // 計入底部安全區域（iPhone Home Indicator 等）
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomPadding),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: const [
          BoxShadow(
            blurRadius: 16,
            color: Colors.black12,
            offset: Offset(0, -4),
          ),
        ],
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 拖拉把手視覺提示
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // 座標卡片（緯度 / 經度並排）
          Row(
            children: [
              Expanded(
                child: _CoordTile(
                  label: '緯度',
                  value: latLng.latitude.toStringAsFixed(6),
                  icon: Icons.north_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _CoordTile(
                  label: '經度',
                  value: latLng.longitude.toStringAsFixed(6),
                  icon: Icons.east_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 確認按鈕：偵測國家中顯示 loading，完成後自動關閉頁面
          FilledButton.icon(
            onPressed: isDetecting ? null : onConfirm,
            icon: isDetecting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline),
            label: Text(isDetecting ? '偵測國家中…' : '確認此位置'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 單一座標顯示卡片
class _CoordTile extends StatelessWidget {
  const _CoordTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              Text(
                value,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
