import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

// ── PhotoStorage ──────────────────────────────────────────────────────────────
//
// 共用的「照片寫入」邏輯，原本在 create_marker_page.dart 與
// marker_detail_page.dart 各自重複一份（_copyToDocuments），
// 這裡合併成單一函式，行為與輸出格式完全不變：
//   把使用者選取/拍攝的照片複製到目前裝置的 docs/photos/ 資料夾，
//   回傳絕對路徑 docs/photos/<時間戳毫秒>.<副檔名>。

class PhotoStorage {
  PhotoStorage._();

  /// 將 [xfile] 複製到目前裝置的 docs/photos/ 資料夾，
  /// 回傳複製後的絕對路徑（docs/photos/<時間戳毫秒>.<副檔名>）。
  static Future<String> copyToPhotos(XFile xfile) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final photosDir = Directory(p.join(docsDir.path, 'photos'));
    if (!photosDir.existsSync()) {
      await photosDir.create(recursive: true);
    }
    final ext = p.extension(xfile.name).isNotEmpty
        ? p.extension(xfile.name)
        : '.jpg';
    final destPath = p.join(
        photosDir.path, '${DateTime.now().millisecondsSinceEpoch}$ext');
    await File(xfile.path).copy(destPath);
    return destPath;
  }
}
