import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/preferences_service.dart';

// ── 旅程「自動判定到達」設定 ──────────────────────────────────────────────────
//
// 存放在 PreferencesService（SharedPreferences）：
//   - enabled：新增標記時是否自動判定到達（預設開）
//   - thresholdMeters：判定距離 50 / 100 / 150 / 300 / 500 公尺（預設 150）

class TripArrivalSettings {
  const TripArrivalSettings({
    this.enabled = true,
    this.thresholdMeters = PreferencesService.defaultArrivalThreshold,
  });

  final bool enabled;
  final int thresholdMeters;

  TripArrivalSettings copyWith({bool? enabled, int? thresholdMeters}) =>
      TripArrivalSettings(
        enabled: enabled ?? this.enabled,
        thresholdMeters: thresholdMeters ?? this.thresholdMeters,
      );
}

class TripArrivalSettingsNotifier extends AsyncNotifier<TripArrivalSettings> {
  PreferencesService get _prefs => PreferencesService.instance;

  @override
  Future<TripArrivalSettings> build() async => TripArrivalSettings(
        enabled: await _prefs.getAutoArrivalEnabled(),
        thresholdMeters: await _prefs.getArrivalThresholdMeters(),
      );

  Future<void> setEnabled(bool value) async {
    await _prefs.setAutoArrivalEnabled(value);
    final current = state.valueOrNull ?? const TripArrivalSettings();
    state = AsyncData(current.copyWith(enabled: value));
  }

  Future<void> setThresholdMeters(int meters) async {
    await _prefs.setArrivalThresholdMeters(meters);
    final current = state.valueOrNull ?? const TripArrivalSettings();
    state = AsyncData(current.copyWith(thresholdMeters: meters));
  }
}

final tripArrivalSettingsProvider =
    AsyncNotifierProvider<TripArrivalSettingsNotifier, TripArrivalSettings>(
        TripArrivalSettingsNotifier.new);
