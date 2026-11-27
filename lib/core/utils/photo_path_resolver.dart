import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

// ── PhotoPathResolver ─────────────────────────────────────────────────────────
//
// 背景：MarkerEntity.photoPaths 存的是「建立/編輯當下」那台裝置的絕對路徑
// （例如 docsDir/photos/xxx.jpg）。換裝置或重新安裝後，App 沙盒目錄的
// 絕對路徑會改變，資料庫裡的舊路徑因此失效；但照片檔案本身（還原備份後）
// 其實已經正確落在「目前裝置」的 docsDir/photos/ 底下，只是檔名相同、
// 上層目錄不同而已。
//
// 這個類別只負責「讀取時」把舊路徑重新映射到目前裝置上實際可用的路徑，
// 純粹是顯示層的相容處理，絕對不會、也不可以讀寫資料庫裡的 photo_paths。

class PhotoPathResolver {
  PhotoPathResolver._();

  /// 目前裝置上的 photos 資料夾絕對路徑；由 [init] 設定一次。
  static String? _photosDir;

  /// App 啟動時初始化一次（需在 runApp 之前 await 完成）。
  static Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    _photosDir = p.join(docs.path, 'photos');
  }

  /// 僅供測試使用：直接指定 photos 資料夾路徑，
  /// 略過真實的 getApplicationDocumentsDirectory() 平台呼叫。
  static void initForTest(String photosDir) {
    _photosDir = photosDir;
  }

  /// 將資料庫中儲存的路徑 [stored] 解析為目前裝置上實際可用的路徑。
  ///
  /// 解析順序：
  ///   1. [stored] 原樣存在 → 直接回傳原路徑
  ///   2. 否則把反斜線換成斜線（相容 Windows 風格路徑），取出檔名
  ///      （路徑最後一段），與目前裝置的 photos 資料夾組合，
  ///      若該路徑存在則回傳這個新路徑
  ///   3. 以上都找不到 → 回傳原字串，讓既有的「破圖」顯示邏輯照常運作
  ///
  /// 尚未呼叫 [init]（[_photosDir] 為 null）時只會執行第 1、3 步，
  /// 不會嘗試組新路徑；任何情況下都不會拋出例外。
  static String resolve(String stored) {
    if (_existsSafe(stored)) return stored;

    final photosDir = _photosDir;
    if (photosDir != null && stored.isNotEmpty) {
      // 相容 Windows 反斜線路徑：統一換成斜線後取最後一段當檔名
      final normalized = stored.replaceAll('\\', '/');
      final fileName = normalized.split('/').last;

      if (fileName.isNotEmpty) {
        final candidate = p.join(photosDir, fileName);
        if (_existsSafe(candidate)) return candidate;
      }
    }

    return stored;
  }

  /// 解析後的路徑是否實際存在於目前裝置上。
  static bool exists(String stored) => _existsSafe(resolve(stored));

  /// 批次解析整個路徑清單（維持原本順序）。
  static List<String> resolveAll(List<String> stored) =>
      stored.map(resolve).toList();

  /// 安全地檢查檔案是否存在；任何例外都視為「不存在」，絕不往外拋出。
  static bool _existsSafe(String path) {
    if (path.isEmpty) return false;
    try {
      return File(path).existsSync();
    } catch (_) {
      return false;
    }
  }
}
