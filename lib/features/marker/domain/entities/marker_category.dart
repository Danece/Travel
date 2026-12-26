/// 標記種類
///
/// 資料庫只存 [name]（例如 'attraction'），新增種類不需要 migration；
/// 不認得的值（舊版或手動編輯的 CSV）一律當作「景點」。
///
/// 1.9.0：依設計稿加入夜景、溫泉、咖啡、市集，並保留舊有的「娛樂」，共 13 種。
/// 列舉順序＝下拉選單與篩選的顯示順序（只影響顯示，不影響已存資料）。
/// 圖示由 `CategoryIcon` 自繪；[emoji] 只留給純文字輸出（分享文字等）。
enum MarkerCategory {
  attraction('景點', 'Attraction', '🏛️'),
  culture('文化', 'Culture', '🎭'),
  food('美食', 'Food', '🍜'),
  accommodation('住宿', 'Accommodation', '🏨'),
  transport('交通', 'Transport', '✈️'),
  shopping('購物', 'Shopping', '🛍️'),
  nature('自然', 'Nature', '🌿'),
  nightView('夜景', 'Night view', '🌃'),
  hotSpring('溫泉', 'Hot spring', '♨️'),
  cafe('咖啡', 'Café', '☕'),
  market('市集', 'Market', '🏪'),
  entertainment('娛樂', 'Entertainment', '🎡'),
  other('其他', 'Other', '📍');

  const MarkerCategory(this.label, this.labelEn, this.emoji);

  final String label;
  final String labelEn;
  final String emoji;

  String get display => '$emoji $label';

  String localizedLabel(bool isEn) => isEn ? labelEn : label;
  String localizedDisplay(bool isEn) => '$emoji ${localizedLabel(isEn)}';

  static MarkerCategory fromString(String value) =>
      MarkerCategory.values.firstWhere(
        (c) => c.name == value,
        orElse: () => MarkerCategory.attraction,
      );
}
