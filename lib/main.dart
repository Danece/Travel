import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/utils/photo_path_resolver.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.delayed(Duration.zero);
  // 初始化照片路徑解析器，讓換裝置/重新安裝後的舊照片路徑能正確重新映射
  await PhotoPathResolver.init();
  runApp(const ProviderScope(child: TravelMarkApp()));
}
