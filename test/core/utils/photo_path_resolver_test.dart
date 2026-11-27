import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:travel_mark/core/utils/photo_path_resolver.dart';

void main() {
  // ⚠️ 這個測試必須是整個檔案「第一個」執行的測試案例：
  // PhotoPathResolver._photosDir 是靜態欄位，在同一個測試 isolate 中
  // 會跨測試案例保留狀態；一旦下面任何測試呼叫過 initForTest()，
  // 就再也無法驗證「尚未初始化」這個情境了。
  test('尚未初始化時呼叫 resolve/exists 不會拋出例外，直接回傳原字串', () {
    const missing = '/not/exist/path.jpg';

    expect(() => PhotoPathResolver.resolve(missing), returnsNormally);
    expect(PhotoPathResolver.resolve(missing), missing);

    expect(() => PhotoPathResolver.exists(missing), returnsNormally);
    expect(PhotoPathResolver.exists(missing), isFalse);

    // 空字串在尚未初始化時也不可拋出例外
    expect(() => PhotoPathResolver.resolve(''), returnsNormally);
    expect(PhotoPathResolver.resolve(''), '');
  });

  group('已初始化後的解析邏輯', () {
    late Directory tempRoot;
    late Directory photosDir;

    setUp(() {
      // 用系統暫存目錄模擬「目前裝置上的 photos 資料夾」
      tempRoot =
          Directory.systemTemp.createTempSync('photo_path_resolver_test_');
      photosDir = Directory(p.join(tempRoot.path, 'photos'))
        ..createSync(recursive: true);
      PhotoPathResolver.initForTest(photosDir.path);
    });

    tearDown(() {
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    test('原路徑存在 → 直接回傳原路徑', () {
      final existing = File(p.join(tempRoot.path, 'existing.jpg'))
        ..writeAsStringSync('fake-image-bytes');

      expect(PhotoPathResolver.resolve(existing.path), existing.path);
    });

    test('原路徑是舊裝置路徑、photos 下有同名檔案 → 回傳新路徑', () {
      const fileName = 'abc123.jpg';
      File(p.join(photosDir.path, fileName)).writeAsStringSync('x');

      // 模擬另一台裝置（或重新安裝前）留下的絕對路徑，目前裝置上不存在
      const oldDevicePath =
          '/old/device/container-uuid/Documents/photos/$fileName';

      final resolved = PhotoPathResolver.resolve(oldDevicePath);

      expect(resolved, p.join(photosDir.path, fileName));
      expect(resolved, isNot(oldDevicePath));
    });

    test('兩者都不存在 → 回傳原字串', () {
      const missing = '/old/device/photos/not_here.jpg';

      expect(PhotoPathResolver.resolve(missing), missing);
      expect(PhotoPathResolver.exists(missing), isFalse);
    });

    test('含反斜線的路徑（Windows 風格）可解析', () {
      const fileName = 'windows_style.png';
      File(p.join(photosDir.path, fileName)).writeAsStringSync('x');

      final windowsPath = 'C:\\Users\\old_device\\Documents\\photos\\$fileName';
      final resolved = PhotoPathResolver.resolve(windowsPath);

      expect(resolved, p.join(photosDir.path, fileName));
    });

    test('中文檔名與含空白的檔名可解析', () {
      const fileName = '台灣 風景 照片.jpg';
      File(p.join(photosDir.path, fileName)).writeAsStringSync('x');

      const oldPath = '/old/device/photos/$fileName';
      final resolved = PhotoPathResolver.resolve(oldPath);

      expect(resolved, p.join(photosDir.path, fileName));
      expect(PhotoPathResolver.exists(oldPath), isTrue);
    });

    test('空字串輸入不拋出例外', () {
      expect(() => PhotoPathResolver.resolve(''), returnsNormally);
      expect(PhotoPathResolver.resolve(''), '');

      expect(() => PhotoPathResolver.exists(''), returnsNormally);
      expect(PhotoPathResolver.exists(''), isFalse);
    });

    test('resolveAll 會依序批次解析整個路徑清單', () {
      const fileName = 'batch.jpg';
      File(p.join(photosDir.path, fileName)).writeAsStringSync('x');
      const oldPath = '/old/device/photos/$fileName';
      const missing = '/old/device/photos/missing.jpg';

      final result = PhotoPathResolver.resolveAll([oldPath, missing]);

      expect(result[0], p.join(photosDir.path, fileName));
      expect(result[1], missing);
    });
  });
}
