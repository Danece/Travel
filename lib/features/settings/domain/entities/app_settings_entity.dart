import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:flutter/material.dart';

part 'app_settings_entity.freezed.dart';

@freezed
sealed class AppSettingsEntity with _$AppSettingsEntity {
  const factory AppSettingsEntity({
    @Default(ThemeMode.system) ThemeMode themeMode,
    @Default('zh-TW') String locale,
    /// 預設國家（countryNameMap 的英文鍵）；空字串表示未設定
    @Default('') String defaultCountry,
  }) = _AppSettingsEntity;
}
