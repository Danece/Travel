import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// ── NetworkTypeService ────────────────────────────────────────────────────────
//
// 透過 MainActivity 的 MethodChannel（com.travelmark.app/network）
// 以 Android ConnectivityManager 判斷目前是否為行動網路，不另外引入套件。
// 任何失敗（非 Android、MissingPlugin、原生端錯誤）一律視為「不是行動網路」，
// 不阻擋備份。

class NetworkTypeService {
  NetworkTypeService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  /// 全域單例
  static final NetworkTypeService instance = NetworkTypeService();

  static const channelName = 'com.travelmark.app/network';

  final MethodChannel _channel;

  /// 目前是否走行動網路；偵測失敗時回傳 false
  Future<bool> isCellular() async {
    try {
      return await _channel.invokeMethod<bool>('isCellular') ?? false;
    } catch (e) {
      debugPrint('[Network] 無法判斷網路類型，視為非行動網路：$e');
      return false;
    }
  }
}
