import 'package:flutter/material.dart';

import 'weather_icon_widget.dart';

/// 手動選擇天氣狀況（晴天、多雲、陰天、雨天…）。
///
/// 天氣 API 只有當日統計，不一定符合記錄當下的天氣，所以讓使用者自行調整：
/// - 點選一個 Chip 即選取；再點一次已選取的 Chip 取消（不記錄天氣狀況）
/// - [selected] 不在可選清單內（例如 API 帶入的「強雷陣雨」）時，
///   會額外顯示在最前面，讓目前的值看得到、也能改選其他
class WeatherConditionPicker extends StatelessWidget {
  const WeatherConditionPicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  /// 目前的天氣代碼；null 表示未選擇
  final String? selected;

  /// 選擇改變時呼叫；取消選取時傳 null
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final options = [
      if (selected != null && !kSelectableWeatherConditions.contains(selected))
        selected!,
      ...kSelectableWeatherConditions,
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final c in options)
          ChoiceChip(
            key: ValueKey('weather-option-$c'),
            avatar: WeatherIconWidget(condition: c, size: 18),
            label: Text(weatherConditionLabel(c)),
            selected: selected == c,
            showCheckmark: false,
            onSelected: (on) => onChanged(on ? c : null),
          ),
      ],
    );
  }
}
