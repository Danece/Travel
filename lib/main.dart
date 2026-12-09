import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/utils/photo_path_resolver.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.delayed(Duration.zero);
  // 初始化照片路徑解析器，讓換裝置/重新安裝後的舊照片路徑能正確重新映射
  await PhotoPathResolver.init();
  // 註冊 PDF 用中文字型（Noto Sans TC）的 OFL 授權；
  // 回呼只在開啟授權頁時才執行，啟動時不讀檔
  LicenseRegistry.addLicense(() async* {
    final ofl = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Noto Sans TC'], ofl);
  });
  runApp(const ProviderScope(child: TravelMarkApp()));
}
