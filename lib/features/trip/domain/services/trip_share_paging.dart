import 'trip_share_data.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 旅程分享圖片：分頁規則（純函式，不依賴 UI）
// ══════════════════════════════════════════════════════════════════════════════
//
// 規則：
// - 每張卡片最多 [kTripShareStopsPerCard] 個停靠點
// - 依天順序填入；一天放不下時，剩下的停靠點移到下一張，
//   下一張重複當天標題並標「（續）」（[TripShareCardDay.continued]）
// - 沒有安排的天顯示「（未安排）」，占 1 個名額，避免長行程的空白天把單張撐得過長
// - 第一張含封面、最後一張含花費區（由卡片依 isFirst / isLast 決定，不占名額）
// - 至少一張：沒有任何天與停靠點時仍產生一張只有封面的卡片

/// 每張卡片最多的停靠點數
const kTripShareStopsPerCard = 8;

/// 總張數超過此數時，預覽頁提示「行程較長，將產生 N 張圖片」
const kTripShareLongTripCards = 6;

/// 一張卡片上某一天的區塊
class TripShareCardDay {
  const TripShareCardDay({
    required this.day,
    required this.stops,
    required this.continued,
  });

  final TripShareDay day;

  /// 這張卡片上要畫的停靠點（當天停靠點的連續片段）
  final List<TripShareStop> stops;

  /// 是否為前一張的延續（標題加「（續）」）
  final bool continued;
}

/// 一張卡片
class TripShareCardPage {
  const TripShareCardPage({
    required this.index,
    required this.total,
    required this.days,
  });

  /// 第幾張（0 起算）
  final int index;

  /// 總張數
  final int total;
  final List<TripShareCardDay> days;

  /// 第一張：含封面
  bool get isFirst => index == 0;

  /// 最後一張：含花費區
  bool get isLast => index == total - 1;

  /// 這張卡片的停靠點數
  int get stopCount => days.fold(0, (n, d) => n + d.stops.length);
}

/// 依 [maxStops] 把 [data] 的停靠點切成多張卡片
List<TripShareCardPage> paginateTripShare(
  TripShareData data, {
  int maxStops = kTripShareStopsPerCard,
}) {
  assert(maxStops > 0);
  final pages = <List<TripShareCardDay>>[];
  var current = <TripShareCardDay>[];
  var used = 0; // 目前這張已用掉的名額

  // 目前這張滿了就換下一張
  void ensureRoom() {
    if (used >= maxStops) {
      pages.add(current);
      current = <TripShareCardDay>[];
      used = 0;
    }
  }

  for (final day in data.days) {
    // 沒有安排的天：占 1 個名額
    if (day.stops.isEmpty) {
      ensureRoom();
      current
          .add(TripShareCardDay(day: day, stops: const [], continued: false));
      used++;
      continue;
    }

    // 有停靠點的天：盡量塞進目前這張，剩下的換張並標「（續）」
    var start = 0;
    while (start < day.stops.length) {
      ensureRoom();
      final take = (maxStops - used).clamp(0, day.stops.length - start);
      current.add(TripShareCardDay(
        day: day,
        stops: day.stops.sublist(start, start + take),
        continued: start > 0,
      ));
      used += take;
      start += take;
    }
  }
  // 最後一張（沒有任何天時也保留一張只有封面的卡片）
  if (current.isNotEmpty || pages.isEmpty) pages.add(current);

  return [
    for (final (i, days) in pages.indexed)
      TripShareCardPage(index: i, total: pages.length, days: days),
  ];
}
